// The storage guarantees: Kten reads back what it wrote, in both forms, and a
// log survives a torn or damaged record without losing the ones around it.
// Also that a Codex patch lands where its context says, or changes nothing,
// and that stopping a turn kills the command it is waiting on.

#include <unistd.h>

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>

#include <map>

#include "harmony/apply_patch.h"
#include "harmony/cancel.h"
#include "harmony/kten.h"
#include "harmony/kten_log.h"
#include "harmony/reasoning_transfer.h"
#include "harmony/store.h"
#include "harmony/tools.h"

using namespace harmony;

namespace {

int failures = 0;

void check(bool condition, const char *what) {
    if (!condition) {
        std::fprintf(stderr, "FAILED: %s\n", what);
        ++failures;
    }
}

std::string temp_directory() {
    char pattern[] = "/tmp/harmony-store-XXXXXX";
    return mkdtemp(pattern);
}

Kten sample() {
    return Kten::object("Sample")
        .set("text", "quote \" slash \\ newline \n tab \t done \xE2\x9C\x93")
        .set("count", static_cast<std::int64_t>(-1234567890123))
        .set("flag", true)
        .set("real", Kten::floating(2.5))
        .set("raw", Kten::bytes({0, 1, 254, 255}))
        .set("none", Kten::null())
        .set("list", Kten::list({Kten::integer(1), Kten::text("two"), Kten::list()}))
        .set("bare", Kten::object("").set("inner", 7))
        .set("case", Kten::variant("Some", {Kten::integer(3)}))
        .set("unit", Kten::variant("Complete"));
}

void kten_round_trips() {
    Kten value = sample();
    std::string text = kten_to_text(value);
    check(text.find('\n') == std::string::npos, "text form stays on one line");
    std::optional<Kten> from_text = kten_from_text(text);
    check(from_text && kten_to_text(*from_text) == text, "text form round-trips");
    std::optional<Kten> from_binary = kten_decode(kten_encode(value));
    check(from_binary && kten_to_text(*from_binary) == text, "binary form round-trips");

    std::vector<std::uint8_t> bytes = kten_encode(value);
    for (std::size_t cut = 0; cut < bytes.size(); ++cut) {
        std::vector<std::uint8_t> shorter(bytes.begin(), bytes.begin() + static_cast<long>(cut));
        check(!kten_decode(shorter), "a short binary frame fails the decode");
    }
    check(!kten_from_text("Sample { text: \"open"), "unterminated text fails the parse");
    check(!kten_from_text("[1, 2"), "unterminated list fails the parse");
}

void log_survives_damage() {
    std::string path = temp_directory() + "/log.kten";
    {
        KtenLogContents contents;
        std::optional<KtenLog> log = KtenLog::open(path, contents);
        check(log && contents.records.empty(), "a new log opens empty");
        for (int index = 0; index < 3; ++index) {
            log->append(Kten::object("Entry").set("index", index));
        }
    }
    {
        std::fstream file(path, std::ios::in | std::ios::out | std::ios::binary);
        std::string bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
        std::size_t second = bytes.find('\n') + 1;
        bytes[second + 20] ^= 1;
        bytes += "0badc0de Entry { index: 9";
        file.seekp(0);
        file << bytes;
    }
    KtenLogContents contents;
    std::optional<KtenLog> log = KtenLog::open(path, contents);
    check(contents.records.size() == 2, "the damaged record is dropped, its neighbours kept");
    check(contents.skipped == 1, "the damaged record is reported");
    check(contents.truncated_tail, "the torn tail is cut off");
    log->append(Kten::object("Entry").set("index", 3));
    KtenLogContents after = kten_log_read(path);
    check(after.records.size() == 3 && !after.truncated_tail,
          "an append after recovery starts on a clean line");
}

void store_keeps_a_conversation_tree() {
    std::string directory = temp_directory();
    std::string conversation_id;
    std::string first_answer;
    {
        std::string error;
        std::unique_ptr<Store> store = Store::open(directory, error);
        check(store != nullptr, "the store opens");
        std::string second_error;
        check(Store::open(directory, second_error) == nullptr, "a second opener is refused");

        std::string project = local_project(*store);
        std::optional<Conversation> conversation = store->create_conversation(project, "t", "m");
        conversation_id = conversation->id;
        std::optional<StoredMessage> question =
            store->append_message(conversation_id, "", user_message("question"), "");
        Output answer;
        answer.kind = Output::Kind::Reason;
        answer.text = "first";
        answer.full_reasoning = true;
        answer.origin = "anthropic";
        answer.signature = "provider-signature";
        std::optional<StoredMessage> first =
            store->append_message(conversation_id, question->id, assistant_message({answer}), "m");
        first_answer = first->id;
        answer.text = "second";
        store->append_message(conversation_id, question->id, assistant_message({answer}), "m");
        check(store->siblings(conversation_id, first_answer).size() == 2,
              "a regenerate is a sibling");
        check(store->select_branch(conversation_id, first_answer), "a branch can be selected");
    }
    std::string error;
    std::unique_ptr<Store> store = Store::open(directory, error);
    std::vector<StoredMessage> path = store->active_path(conversation_id);
    check(path.size() == 2 && path.back().id == first_answer,
          "the selected branch is what reopens");
    check(path.size() == 2 && path.back().message.outputs.at(0).text == "first",
          "a message's content reopens");
    check(path.size() == 2 && path.back().message.outputs.at(0).full_reasoning,
          "full reasoning metadata reopens");
    check(store->delete_conversation(conversation_id) && store->messages(conversation_id).empty(),
          "a deleted conversation is gone");
}

void reasoning_only_crosses_compatible_model_routes() {
    Output thought;
    thought.kind = Output::Kind::Reason;
    thought.text = "complete reasoning";
    thought.signature = "provider-signature";
    thought.origin = "anthropic";
    thought.full_reasoning = true;
    Message history = assistant_message({thought});

    Message open_to_open = reasoning_for_model(history, "claude-sonnet-5", "openrouter",
                                               "meta-llama/llama-4");
    check(open_to_open.outputs.size() == 1 && open_to_open.outputs[0].text == "complete reasoning" &&
              open_to_open.outputs[0].signature.empty(),
          "full reasoning crosses to an open-weight model without its signature");

    Message open_to_closed = reasoning_for_model(history, "qwen/qwen3", "gateway", "openai:gpt-6");
    check(open_to_closed.outputs.empty(), "full reasoning is dropped when the target requires signed reasoning");
    Message closed_to_closed = reasoning_for_model(history, "claude-sonnet-5", "anthropic", "claude-opus-5");
    check(closed_to_closed.outputs.empty(), "full reasoning is dropped between closed models");

    thought.full_reasoning = false;
    thought.origin = "responses";
    history = assistant_message({thought});
    Message encrypted_to_open = reasoning_for_model(history, "openai:gpt-6", "openrouter",
                                                    "deepseek/deepseek-r2");
    check(encrypted_to_open.outputs.empty(), "encrypted reasoning summaries are dropped on a model switch");

    Message same_model = reasoning_for_model(history, "openai:gpt-6", "gateway", "openai:gpt-6");
    check(same_model.outputs.size() == 1 && same_model.outputs[0].signature == "provider-signature",
          "a model keeps its own signed reasoning on the same API route");
}

void patches_apply_by_context() {
    std::map<std::string, std::string> disk = {
        {"a.py", "def one():\n    return 1\n\ndef two():\n    return 1\n"},
        {"old.txt", "gone\n"}};
    PatchFiles files;
    files.read = [&](const std::string &path, std::string &error) -> std::optional<std::string> {
        auto it = disk.find(path);
        error = "No such file or directory (os error 2)";
        return it == disk.end() ? std::nullopt : std::optional<std::string>(it->second);
    };
    files.resolve = [](const std::string &path) { return "/work/" + path; };
    files.write = [&](const std::string &path, const std::string &contents) {
        disk[path] = contents;
        return std::string();
    };
    files.remove = [&](const std::string &path) {
        disk.erase(path);
        return std::string();
    };
    PatchOutcome done = apply_patch_text("*** Begin Patch\n"
                                         "*** Update File: a.py\n"
                                         "@@ def two():\n"
                                         "-    return 1\n"
                                         "+    return 2\n"
                                         "*** Add File: new.txt\n"
                                         "+hello\n"
                                         "*** Delete File: old.txt\n"
                                         "*** End Patch\n",
                                         files);
    check(done.ok, "a patch applies");
    check(disk["a.py"] == "def one():\n    return 1\n\ndef two():\n    return 2\n",
          "the @@ context picks the second match");
    check(disk["new.txt"] == "hello\n" && disk.count("old.txt") == 0, "files are added and deleted");
    PatchOutcome missed = apply_patch_text("*** Begin Patch\n"
                                           "*** Add File: other.txt\n"
                                           "+x\n"
                                           "*** Update File: a.py\n"
                                           "@@\n"
                                           "-    return 9\n"
                                           "+    return 3\n"
                                           "*** End Patch",
                                           files);
    check(!missed.ok && disk.count("other.txt") == 0, "a patch that does not apply writes nothing");
    check(missed.report == "apply_patch verification failed: Failed to find expected lines in /work/a.py:\n"
                           "    return 9",
          "a miss reads as Codex reports it");
    check(done.report == "Success. Updated the following files:\nA new.txt\nM a.py\nD old.txt\n",
          "the summary lists added, then modified, then deleted, as Codex does");

    // Codex's own cases: a heredoc-wrapped patch, interleaved chunks with an
    // end-of-file append, and a hunk line without a marker.
    disk["i.txt"] = "a\nb\nc\nd\ne\nf\n";
    PatchOutcome interleaved = apply_patch_text("<<'EOF'\n*** Begin Patch\n*** Update File: i.txt\n@@\n a\n-b\n+B\n"
                                                "@@\n c\n d\n-e\n+E\n@@\n f\n+g\n*** End of File\n*** End Patch\nEOF\n",
                                                files);
    check(interleaved.ok && disk["i.txt"] == "a\nB\nc\nd\nE\nf\ng\n", "interleaved chunks apply inside a heredoc");
    PatchOutcome bad = apply_patch_text("*** Begin Patch\n*** Update File: i.txt\n@@\n-a\nbad\n*** End Patch", files);
    check(bad.report == "apply_patch verification failed: invalid hunk at line 5, Expected update hunk to start "
                        "with a @@ context marker, got: 'bad'",
          "parse errors carry Codex's line numbers");
}

void stopping_kills_a_command() {
    auto started = std::chrono::steady_clock::now();
    std::string output;
    {
        CancelScope scope([started] {
            return std::chrono::steady_clock::now() - started > std::chrono::milliseconds(300);
        });
        output = run_routed_command("sleep 30 & sleep 30");
    }
    check(std::chrono::steady_clock::now() - started < std::chrono::seconds(5), "a stopped command ends at once");
    check(output.find("stopped by the person") != std::string::npos, "a stopped command says so");
}

}  // namespace

int main() {
    kten_round_trips();
    log_survives_damage();
    store_keeps_a_conversation_tree();
    reasoning_only_crosses_compatible_model_routes();
    patches_apply_by_context();
    stopping_kills_a_command();
    if (failures == 0) {
        std::printf("harmony-core-tests: all passed\n");
    }
    return failures == 0 ? 0 : 1;
}
