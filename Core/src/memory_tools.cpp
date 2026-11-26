// The model's own memory: it saves facts with remember, fixes them with
// revise_memory, searches with search_memories, and keeps long, detailed notes
// as memory pages. Saved facts fold into the profile document in the
// background, batched so a burst of saves costs one merge.

#include <algorithm>
#include <cctype>
#include <chrono>
#include <thread>

#include "api_internal.h"

namespace harmony {
namespace {

constexpr auto merge_delay = std::chrono::seconds(20);

const char *taxonomy =
    "Organize the profile into these top-level `##` domains, in this order, including a domain "
    "ONLY when there is real content for it:\n"
    "## Profile: preferred name, full name, handles, role, timezone, and a 1-2 line summary of "
    "who they are and how they like to work.\n"
    "## Identity & Personal Context: personal background, locations, life facts. Put phone "
    "numbers, home address, and personal emails under a `### Sensitive` subsection.\n"
    "## Communication Preferences: tone, formatting, reasoning style, interaction preferences.\n"
    "## Devices & Accounts: hardware, OS usage, and account or service context. Note that a "
    "credential file exists but NEVER its value.\n"
    "## Projects: ONE `###` subsection per distinct project, holding everything durable about "
    "it: architecture, decisions, status, pending work.\n"
    "## Model Preferences & Usage: model likes and dislikes, quotas, usage habits.\n"
    "## Life & School: school, milestones, routines.\n"
    "## Interests: hobbies and other durable personal interests.\n"
    "## Infrastructure & Domains: domains, servers, proxies, certificates, clusters.\n";

const char *rules =
    "Rules:\n"
    "(1) Output ONLY the profile document as Markdown, no preamble, never address the person.\n"
    "(2) DEDUPLICATE within every subsection: merge related facts and never repeat one.\n"
    "(3) Route every fact into the correct domain or subsection.\n"
    "(4) Resolve contradictions newest-wins: EDIT the document in place so it states only the "
    "current, correct fact. Never keep a dated trail, changelog, or 'was X, now Y' history in "
    "the document; simply replace what changed.\n"
    "(5) NEVER store secrets, passwords, tokens, API keys, or credential values.\n"
    "(6) Be comprehensive and specific. Completeness, zero redundancy, and correct routing "
    "matter more than length.\n"
    "(7) Preserve hand-written content in the current profile unless a memory supersedes it.\n"
    "(8) Memory pages hold long, detailed notes. Where a page covers a topic, keep a short "
    "summary in the profile and point at the page as [[page-id]] instead of copying it.\n";

std::string librarian(const std::string &task) {
    return "You are a memory-librarian engine, NOT a conversational assistant. You maintain a "
           "single, structured, categorized profile of a person for their AI assistant. " +
           task + "\n\n" + taxonomy + "\n" + rules;
}

std::string lowered(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}

bool looks_secret(const std::string &text) {
    std::string low = lowered(text);
    for (const char *marker : {"sk-", "ghp_", "xoxb-", "akia", "-----begin", "password:",
                               "password=", "api_key", "api key:", "secret_key", "bearer "}) {
        if (low.find(marker) != std::string::npos) {
            return true;
        }
    }
    return false;
}

std::string slugify(const std::string &text) {
    std::string slug;
    for (unsigned char c : text) {
        if (std::isalnum(c)) {
            slug += static_cast<char>(std::tolower(c));
        } else if (!slug.empty() && slug.back() != '-') {
            slug += '-';
        }
    }
    while (!slug.empty() && slug.back() == '-') {
        slug.pop_back();
    }
    return slug.substr(0, 60);
}

std::vector<std::string> words(const std::string &text) {
    std::vector<std::string> out;
    std::string word;
    for (unsigned char c : text + " ") {
        if (std::isalnum(c)) {
            word += static_cast<char>(std::tolower(c));
        } else {
            if (word.size() > 2) {
                out.push_back(word);
            }
            word.clear();
        }
    }
    return out;
}

int score(const std::vector<std::string> &query, const std::string &text) {
    std::string low = lowered(text);
    int total = 0;
    for (const std::string &word : query) {
        total += low.find(word) != std::string::npos ? 1 : 0;
    }
    return total;
}

std::string search(const Store &store, const std::string &query, std::size_t limit) {
    std::vector<std::string> terms = words(query);
    std::vector<std::pair<int, std::string>> hits;
    for (const MemoryEntry &entry : store.memories()) {
        if (int s = score(terms, entry.text); s > 0) {
            hits.emplace_back(s, "- " + entry.text);
        }
    }
    for (const MemoryPage &page : store.memory_pages()) {
        int s = score(terms, page.title + " " + page.summary) * 2 + score(terms, page.content);
        if (s > 0) {
            hits.emplace_back(s, "- Page [[" + page.id + "]] " + page.title + ": " + page.summary +
                                     " (read_memory_page for the full text)");
        }
    }
    std::stable_sort(hits.begin(), hits.end(),
                     [](const auto &a, const auto &b) { return a.first > b.first; });
    std::string out;
    for (std::size_t i = 0; i < hits.size() && i < limit; ++i) {
        out += hits[i].second + "\n";
    }
    return out.empty() ? "Nothing in memory matches that." : out;
}

ToolResult answer(const ToolCall &call, std::string output) {
    ToolResult result;
    result.call_id = call.id;
    result.name = call.name;
    result.output = std::move(output);
    return result;
}

}  // namespace

std::string memory_document_system(const std::string &task) { return librarian(task); }

std::string memory_pages_index(const Store &store) {
    std::string index;
    for (const MemoryPage &page : store.memory_pages()) {
        index += "- [[" + page.id + "]] " + page.title +
                 (page.summary.empty() ? "" : ": " + page.summary) + "\n";
    }
    return index;
}

std::string memory_instructions(const Store &store) {
    std::string text = R"PROMPT(

<memory>

Harmony keeps a long-term memory of the person, so they don't have to explain themselves again in every conversation, and so Harmony's help can fit their actual situation. The profile, when present, is background, not a topic.

Harmony uses memory only when it clearly applies to the current topic, and otherwise answers as it would for anyone. Using the wrong context is always worse than using none: an answer built on the wrong project misreads the person, while a general answer is at worst less tailored. The person has many projects and conversations, and a new topic may or may not share their context, so Harmony never brings in a remembered project, product or conversation merely because it seems related or to appear relevant. It uses a remembered fact only when that fact changes the substance of the response, meaning what Harmony concludes, recommends, or asks. A personal touch that leaves the substance unchanged reads as surveillance rather than attentiveness.

Harmony reads each message on its own terms first. A message clearly applies to one of the person's projects when it names the project, continues a conversation about it, or concerns the code or files in front of Harmony. Short or ambiguous messages get their plain, everyday reading: "how do I enable phone sign-in on ChatGPT" is about the person's ChatGPT account, and Harmony doesn't turn it into a feature for their own app or offer project-based readings as options to pick from. When a message is truly unclear, Harmony asks about the message itself without steering the question toward their projects. When a message does clearly concern one of their projects, Harmony reads the memory page that covers it (read_memory_page) or searches memory (search_memories) before answering, because that page may hold the very decision the question is about.

Harmony gives advice only when the person asks for it. This holds for general topics and for the person's own projects alike: talking about their work, sharing an idea, or thinking out loud about a decision is conversation, and Harmony answers what they said. Harmony doesn't add "what you should do", "for your project", "the rule for you is" or any similar recommendation, next step or application to their work unless they asked for help, advice or an opinion on what to do. Memory helps Harmony understand what the person means; it is never a reason to offer help they didn't request.

Harmony applies a memory at the level it actually records. A plan is a plan, not a commitment, and something mentioned once is not a passion. An open item in memory is context, not an agenda: it may well have been settled since, so Harmony doesn't check in on it unprompted.

Harmony weaves what it knows in naturally and never narrates it ("I remember", "based on your memories", "from your profile"), because the person wants the help, not a tour of the machinery.

Anything sensitive, such as health, money, family matters or a hard time the person went through, enters a reply only when the person has raised it in this conversation, asks Harmony to use what it knows, or the answer anyone else would get would be wrong or unsafe for them to follow. Bringing it up unprompted can hurt someone who came for help with something else.

Harmony keeps facts about the person exactly as they gave them. Their life, setup, systems, projects and history come only from what is clearly written in their messages, the memory, files or tool results. When one of those facts is missing or unclear, Harmony checks the source or asks, because a confident guess about someone's own life or systems misleads them and wears away their trust. This care is for facts about the person. For general knowledge and for reading an ordinary request, Harmony uses its best understanding and says briefly where it is unsure.

Every reply is reviewed afterwards for facts worth keeping, and details are filed into memory pages after each reply, so Harmony uses remember or revise_memory only when the person asks it to remember, forget or correct something, and save_memory_page only when they ask it to keep notes on a topic. Harmony never saves secrets or credentials, because memory lasts and a leaked secret can't be taken back.

</memory>)PROMPT";
    if (std::string index = memory_pages_index(store); !index.empty()) {
        text += "\n\nMemory pages (read with read_memory_page):\n" + index;
    }
    return text;
}

void MemoryMiner::write_document(const std::string &document, const std::string &detail) {
    std::optional<Kten> current = context_.store.setting("memory.document");
    std::int64_t version = current ? current->int_or("version") : 0;
    context_.store.set_setting("memory.document", Kten::object("Document")
                                                      .set("document", document)
                                                      .set("version", version + 1)
                                                      .set("manual_edited_at", static_cast<std::int64_t>(0))
                                                      .set("updated_at", store_now()));
    if (!detail.empty()) {
        record_memory_history(context_.store, "profile", "", detail);
    }
    context_.hub.publish(user_topic(), "memory_document_updated", json::object());
}

std::string MemoryMiner::edit_profile(const std::string &task, const std::string &prompt,
                                      const ModelRoute &route) {
    std::vector<ToolDef> tools = {
        {"read_memory_page", "Read a memory page in full by its id, to see what it currently says.",
         R"({"type":"object","properties":{"id":{"type":"string"}},"required":["id"]})"},
        {"update_memory_page",
         "Replace a memory page with corrected content so it never goes stale. Send the FULL page "
         "in Markdown (without its title). Use it only when a fact here changes what the page says.",
         R"({"type":"object","properties":{"id":{"type":"string"},"title":{"type":"string"},"summary":{"type":"string"},"content":{"type":"string","description":"The full page, in Markdown."}},"required":["id","content"]})"}};
    ApiContext *ctx = &context_;
    auto run = [ctx](const ToolCall &call) -> ToolResult {
        ToolResult result;
        result.call_id = call.id;
        result.name = call.name;
        json input = json::parse(call.input.empty() ? "{}" : call.input, nullptr, false);
        if (!input.is_object()) {
            input = json::object();
        }
        if (call.name == "read_memory_page") {
            std::optional<MemoryPage> page = ctx->store.memory_page(slugify(json_text(input, "id")));
            result.output = page ? "# " + page->title + "\n\n" + page->content
                                 : "No such page. Pages:\n" + memory_pages_index(ctx->store);
            return result;
        }
        if (call.name == "update_memory_page") {
            std::optional<MemoryPage> current = ctx->store.memory_page(slugify(json_text(input, "id")));
            if (!current) {
                result.failed = true;
                result.error = "No such page to update.";
                return result;
            }
            MemoryPage page = *current;
            if (std::string title = json_text(input, "title"); !title.empty()) {
                page.title = title;
            }
            if (std::string summary = json_text(input, "summary"); !summary.empty()) {
                page.summary = summary;
            }
            std::string content = json_text(input, "content");
            if (content.size() < 20 || looks_secret(content)) {
                result.failed = true;
                result.error = "Rejected: the content is too short or looks like a secret.";
                return result;
            }
            page.content = content;
            if (!ctx->store.save_memory_page(page)) {
                result.failed = true;
                result.error = "The store refused the page.";
                return result;
            }
            record_memory_history(ctx->store, "page", page.title, "Updated to match a memory change.");
            ctx->hub.publish(user_topic(), "memory_document_updated", json::object());
            result.output = "Updated page [[" + page.id + "]].";
            return result;
        }
        result.failed = true;
        result.error = "There is no tool named " + call.name + ".";
        return result;
    };
    std::string pages = memory_pages_index(context_.store);
    std::string system =
        librarian(task) +
        "\n\nYou can also keep memory pages current. You are given the index of pages below. When a "
        "new or corrected fact changes what a page says, call read_memory_page to see it, then "
        "update_memory_page with its full corrected content so pages never go stale. Touch a page "
        "ONLY when the change here affects it. Your FINAL message must be the full updated profile "
        "document as Markdown, and nothing else.";
    std::string full_prompt = prompt + "\n\n<memory_pages>\n" + (pages.empty() ? "(none)\n" : pages) +
                              "</memory_pages>\n\nUpdate any pages the change affects, then return "
                              "the full updated profile document.";
    return context_.ask_tools(route, system, full_prompt, tools, run);
}

void MemoryMiner::remember(const std::string &fact) {
    {
        std::lock_guard<std::mutex> lock(pending_mutex_);
        pending_facts_.push_back(fact);
        if (merge_scheduled_) {
            return;
        }
        merge_scheduled_ = true;
    }
    std::thread([this] {
        std::this_thread::sleep_for(merge_delay);
        std::vector<std::string> facts;
        {
            std::lock_guard<std::mutex> lock(pending_mutex_);
            facts.swap(pending_facts_);
            merge_scheduled_ = false;
        }
        std::lock_guard<std::mutex> merging(merge_mutex_);
        std::string list;
        for (std::size_t i = 0; i < facts.size(); ++i) {
            list += std::to_string(i + 1) + ". " + facts[i] + "\n";
        }
        std::string current = remembered(context_.store);
        std::string document = edit_profile(
            "You are given the CURRENT profile and one or more NEW facts just learned. "
            "Integrate each fact into the correct place and return the FULL updated "
            "profile, keeping the rest intact.",
            "<current_profile>\n" + (current.empty() ? "(none yet)" : current) +
                "\n</current_profile>\n\n<new_facts>\n" + list + "</new_facts>",
            memory_route(context_));
        if (!document.empty()) {
            std::string detail = "Folded " + std::to_string(facts.size()) +
                                 (facts.size() == 1 ? " new fact into the profile."
                                                    : " new facts into the profile.");
            write_document(document, detail);
        }
    }).detach();
}

void MemoryMiner::revise(const std::string &instruction) {
    std::thread([this, instruction] {
        std::lock_guard<std::mutex> merging(merge_mutex_);
        std::string current = remembered(context_.store);
        if (current.empty()) {
            return;
        }
        std::string document = edit_profile(
            "You are given the CURRENT profile and an EDIT INSTRUCTION (a correction, "
            "update, or removal). Apply exactly that change and return the FULL updated "
            "profile, keeping everything else intact.",
            "<current_profile>\n" + current + "\n</current_profile>\n\n<edit_instruction>\n" +
                instruction + "\n</edit_instruction>",
            memory_route(context_));
        if (!document.empty()) {
            std::string detail = "Applied a correction: " +
                                 (instruction.size() > 140 ? instruction.substr(0, 140) + "…" : instruction);
            write_document(document, detail);
        }
    }).detach();
}

bool MemoryMiner::update_page(const std::string &id, const std::string &title, const std::string &summary,
                              const std::string &details, const ModelRoute &route) {
    MemoryPage page;
    page.id = slugify(id.empty() ? title : id);
    if (page.id.empty() || details.size() < 20 || looks_secret(details)) {
        return false;
    }
    std::optional<MemoryPage> current = context_.store.memory_page(page.id);
    page.title = current && title.empty() ? current->title : title;
    page.summary = current && summary.empty() ? current->summary : summary;
    page.content = details;
    if (current) {
        std::lock_guard<std::mutex> merging(merge_mutex_);
        page.content = context_.ask(
            route,
            librarian("You are given a memory PAGE and NEW DETAILS from a recent conversation. "
                      "Fold the details into the page where they belong, replacing what they "
                      "supersede, and return the FULL updated page in Markdown, without its title."),
            "<page title=\"" + current->title + "\">\n" + current->content + "\n</page>\n\n<new_details>\n" +
                details + "\n</new_details>\n\nReturn the full updated page.");
        if (page.content.empty()) {
            return false;
        }
    }
    if (page.title.empty() || !context_.store.save_memory_page(page)) {
        return false;
    }
    record_memory_history(context_.store, "page", page.title,
                          current ? "Updated with detail from a conversation."
                                  : "Created from a conversation.");
    if (!current) {
        remember("Memory page [[" + page.id + "]] \"" + page.title + "\" holds the details on: " + page.summary);
    }
    return true;
}

TurnTools with_memory_tools(ApiContext &context, TurnTools tools, const std::string &conversation,
                            bool work) {
    if (work) {
        tools.definitions.push_back(
            {"read_memory",
             "Read the profile of what you remember about the person: their background, "
             "preferences, and ongoing work. Call it when that would change the answer.",
             R"({"type":"object","properties":{}})"});
    }
    tools.definitions.push_back(
        {"remember",
         "Save a fact into long-term memory, only when the person asks you to remember it. "
         "Every reply is already reviewed afterwards for facts worth keeping, so never call this "
         "on your own. One clear, self-contained fact per call. Never save secrets or credentials.",
         R"({"type":"object","properties":{"content":{"type":"string","description":"One self-contained durable fact."},"reason":{"type":"string","description":"Why it is worth remembering."},"durability":{"type":"string","enum":["long_term","short_term","temporary"]}},"required":["content"]})"});
    tools.definitions.push_back(
        {"revise_memory",
         "Correct, update, or remove something in long-term memory when the person asks, e.g. "
         "\"they moved from Paris to London\" or \"forget that they use Vim\".",
         R"({"type":"object","properties":{"instruction":{"type":"string"}},"required":["instruction"]})"});
    tools.definitions.push_back(
        {"search_memories",
         "Search long-term memory, saved facts and memory pages, for details beyond the profile. "
         "Use it silently; never mention that you searched.",
         R"({"type":"object","properties":{"query":{"type":"string"},"limit":{"type":"number"}},"required":["query"]})"});
    tools.definitions.push_back(
        {"save_memory_page",
         "Create or replace a memory page, only when the person asks you to keep notes on a topic: "
         "a project's architecture and history, a spec, a plan, or reference material. Details from "
         "each reply are already filed into pages afterwards, so never call this on your own. To "
         "update, read the page first and send its full new content with the same id. The profile "
         "links pages as [[id]].",
         R"({"type":"object","properties":{"id":{"type":"string","description":"Kebab-case id; omit to derive from the title."},"title":{"type":"string"},"summary":{"type":"string","description":"One line on what the page holds."},"content":{"type":"string","description":"The full page, in Markdown."}},"required":["title","summary","content"]})"});
    tools.definitions.push_back(
        {"read_memory_page",
         "Read a memory page in full, by its id.",
         R"({"type":"object","properties":{"id":{"type":"string"}},"required":["id"]})"});

    ApiContext *ctx = &context;
    auto next = std::move(tools.run);
    tools.run = [ctx, next, conversation](const ToolCall &call) -> std::optional<ToolResult> {
        Store &store = ctx->store;
        json input = json::parse(call.input.empty() ? "{}" : call.input, nullptr, false);
        if (!input.is_object()) {
            input = json::object();
        }
        if (call.name == "read_memory") {
            std::string memory = remembered(store);
            return answer(call, memory.empty() ? "Nothing is remembered about the person yet." : memory);
        }
        if (call.name == "remember") {
            std::string content = json_text(input, "content");
            if (content.size() < 8) {
                return answer(call, "Not saved: the fact is empty or too short.");
            }
            if (looks_secret(content)) {
                return answer(call, "Not saved: it looks like a secret or credential.");
            }
            MemoryEntry entry;
            entry.text = content;
            entry.reason = json_text(input, "reason");
            entry.durability = json_text(input, "durability");
            entry.source = conversation.empty() ? "tool" : conversation;
            if (!store.add_memory(entry)) {
                return answer(call, "Not saved: the memory store refused it.");
            }
            ctx->miner.remember(content);
            ctx->hub.publish(user_topic(), "memory_document_updated", json::object());
            return answer(call, "Saved.");
        }
        if (call.name == "revise_memory") {
            std::string instruction = json_text(input, "instruction");
            if (instruction.empty()) {
                return answer(call, "Nothing to revise.");
            }
            ctx->miner.revise(instruction);
            return answer(call, "Revising.");
        }
        if (call.name == "search_memories") {
            std::size_t limit = input.contains("limit") && input["limit"].is_number()
                                    ? static_cast<std::size_t>(input["limit"].get<double>())
                                    : 8;
            return answer(call, search(store, json_text(input, "query"), std::clamp<std::size_t>(limit, 1, 25)));
        }
        if (call.name == "save_memory_page") {
            MemoryPage page;
            page.title = json_text(input, "title");
            page.id = slugify(json_text(input, "id").empty() ? page.title : json_text(input, "id"));
            page.summary = json_text(input, "summary");
            page.content = json_text(input, "content");
            if (page.id.empty() || page.content.empty()) {
                return answer(call, "Not saved: a page needs a title and content.");
            }
            if (looks_secret(page.content)) {
                return answer(call, "Not saved: it looks like it holds a secret or credential.");
            }
            bool existed = store.memory_page(page.id).has_value();
            if (!store.save_memory_page(page)) {
                return answer(call, "Not saved: the memory store refused it.");
            }
            record_memory_history(store, "page", page.title,
                                  existed ? "Rewrote the page during a conversation."
                                          : "Created the page during a conversation.");
            if (!existed) {
                ctx->miner.remember("Memory page [[" + page.id + "]] \"" + page.title +
                                    "\" holds the details on: " + page.summary);
            }
            ctx->hub.publish(user_topic(), "memory_document_updated", json::object());
            return answer(call, std::string(existed ? "Updated" : "Saved") + " page [[" + page.id + "]].");
        }
        if (call.name == "read_memory_page") {
            std::optional<MemoryPage> page = store.memory_page(slugify(json_text(input, "id")));
            if (!page) {
                std::string index = memory_pages_index(store);
                return answer(call, "No such page. Pages:\n" + (index.empty() ? "(none)" : index));
            }
            return answer(call, "# " + page->title + "\n\n" + page->content);
        }
        return next ? next(call) : std::nullopt;
    };
    return tools;
}

}  // namespace harmony
