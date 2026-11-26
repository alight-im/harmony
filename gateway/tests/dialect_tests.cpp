#include <cstdio>
#include <string>
#include <vector>

#include "dialect.h"
#include "sse.h"

using namespace gateway;

namespace {

int failures = 0;

void check(bool condition, const char *what) {
    if (!condition) {
        std::fprintf(stderr, "FAIL: %s\n", what);
        ++failures;
    }
}

bool contains(const std::string &text, std::string_view part) {
    return text.find(part) != std::string::npos;
}

Element parse(simdjson::dom::parser &parser, const std::string &json) {
    return parser.parse(json).value();
}

void sse_events_survive_any_split() {
    std::string stream = "event: a\ndata: {\"x\":1}\n\n: comment\r\ndata: line1\ndata: line2\r\n\r\ndata: tail";
    for (std::size_t cut = 0; cut <= stream.size(); ++cut) {
        SseReader reader;
        std::vector<std::string> seen;
        auto record = [&](std::string_view name, std::string_view data) {
            seen.push_back(std::string(name) + "|" + std::string(data));
            return true;
        };
        reader.feed(std::string_view(stream).substr(0, cut), record);
        reader.feed(std::string_view(stream).substr(cut), record);
        reader.flush(record);
        check(seen.size() == 3 && seen[0] == "a|{\"x\":1}" && seen[1] == "|line1\nline2" && seen[2] == "|tail",
              "sse events survive any split");
    }
}

void claude_reasoning_round_trips() {
    std::vector<std::string> events;
    auto decoder = anthropic_decoder("claude-opus-5-5", [&](std::string_view name, std::string_view) {
        events.emplace_back(name);
    });
    const char *stream[] = {
        R"({"type":"message_start","message":{"usage":{"input_tokens":10,"cache_read_input_tokens":90,"output_tokens":1}}})",
        R"({"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}})",
        R"({"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"Let me see."}})",
        R"({"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"SIG"}})",
        R"({"type":"content_block_stop","index":0})",
        R"({"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"toolu_1","name":"read","input":{}}})",
        R"({"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"path\":"}})",
        R"({"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"\"a\"}"}})",
        R"({"type":"content_block_stop","index":1})",
        R"({"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":20}})",
        R"({"type":"message_stop"})",
    };
    for (const char *event : stream) {
        decoder->event("", event);
    }
    const std::string &result = decoder->result();
    check(decoder->ended() && !decoder->failed(), "claude stream completes");
    check(contains(result, R"("encrypted_content":"anthropic:SIG")"), "signature is kept");
    check(contains(result, R"("arguments":"{\"path\":\"a\"}")"), "tool arguments assemble");
    check(decoder->usage().input == 100 && decoder->usage().cached == 90, "cache reads count as input");
    check(!events.empty() && events.front() == "response.created" && events.back() == "response.completed",
          "claude events are framed");

    simdjson::dom::parser parser;
    std::string request = R"({"model":"claude-opus-5-5","reasoning":{"effort":"high"},"input":[)"
                          R"({"role":"user","content":"hi"},)"
                          R"({"type":"reasoning","summary":[{"type":"summary_text","text":"Let me see."}],"encrypted_content":"anthropic:SIG"},)"
                          R"({"type":"reasoning","summary":[],"encrypted_content":"gAAAA-openai"},)"
                          R"({"type":"function_call","call_id":"toolu_1","name":"read","arguments":"{\"path\":"},)"
                          R"({"type":"function_call_output","call_id":"stray","output":"x"}]})";
    ProviderSpec spec = *known_provider("anthropic");
    KeyConfig config;
    config.id = "k";
    config.secret = "secret";
    config.auth = "oauth";
    Key key("anthropic", config);
    Outbound out;
    std::string error;
    check(build_anthropic(parse(parser, request), Call{spec, key, "claude-opus-5-5", 128000, {}}, out, error),
          "claude request builds");
    check(contains(out.body, R"({"type":"thinking","thinking":"Let me see.","signature":"SIG"})"),
          "thinking goes back signed");
    check(!contains(out.body, "gAAAA"), "foreign reasoning is dropped");
    check(contains(out.body, R"("input":{})"), "broken arguments become an empty object");
    check(contains(out.body, R"("tool_use_id":"toolu_1")") && !contains(out.body, "stray"),
          "unanswered tool uses get a result and stray results go");
    check(contains(out.body, "Claude Code") && contains(out.body, R"("effort":"high")"), "oauth identity and effort");
}

void chat_tool_calls_assemble() {
    auto decoder = chat_decoder("glm-5", nullptr);
    const char *stream[] = {
        R"({"choices":[{"delta":{"reasoning_content":"hmm"}}]})",
        R"({"choices":[{"delta":{"tool_calls":[{"index":0,"id":"c1","function":{"name":"a","arguments":"{\"x\""}}]}}]})",
        R"({"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":":1}"}}]}}]})",
        R"({"choices":[{"delta":{"tool_calls":[{"index":1,"id":"c2","function":{"name":"b","arguments":"{}"}}]}}]})",
        R"({"choices":[{"delta":{},"finish_reason":"tool_calls"}]})",
        R"({"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":7}})",
        "[DONE]",
    };
    for (const char *event : stream) {
        decoder->event("", event);
    }
    const std::string &result = decoder->result();
    check(contains(result, R"("call_id":"c1","name":"a","arguments":"{\"x\":1}")"), "first call assembles");
    check(contains(result, R"("call_id":"c2","name":"b")"), "second call starts its own item");
    check(decoder->usage().output == 7, "chat usage is read");
}

void openai_input_is_cleaned() {
    simdjson::dom::parser parser;
    std::string request = R"({"model":"gpt-6-sol","stream":false,"metadata":{"a":"b"},"input":[)"
                          R"({"id":"msg_1","role":"user","content":[{"type":"input_text","text":"hi"}]},)"
                          R"({"type":"reasoning","id":"rs_1","summary":[],"encrypted_content":"anthropic:SIG"},)"
                          R"({"type":"reasoning","id":"rs_2","summary":[],"encrypted_content":"gAAAA"}]})";
    ProviderSpec spec = *known_provider("codex");
    KeyConfig config;
    config.secret = "token";
    config.account_id = "acct";
    Key key("codex", config);
    Outbound out;
    std::string error;
    check(build_responses(parse(parser, request), Call{spec, key, "gpt-6-sol", 0, {}}, out, error), "codex request builds");
    check(!contains(out.body, "anthropic:SIG") && contains(out.body, "gAAAA"), "only OpenAI reasoning is sent");
    check(!contains(out.body, "msg_1") && !contains(out.body, "metadata"), "ids and unknown fields go");
    check(contains(out.body, R"("stream":true)") && contains(out.body, R"("instructions":)") &&
              contains(out.body, "reasoning.encrypted_content"),
          "codex gets what it requires");
}

}  // namespace

int main() {
    sse_events_survive_any_split();
    claude_reasoning_round_trips();
    chat_tool_calls_assemble();
    openai_input_is_cleaned();
    if (failures == 0) {
        std::printf("gateway tests passed\n");
    }
    return failures == 0 ? 0 : 1;
}
