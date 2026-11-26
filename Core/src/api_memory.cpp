// Memory: what the assistant keeps about the person across conversations. The
// harness reads each exchange for lasting facts, which it folds into a profile
// every turn is given, and for detail, which goes into memory pages.

#include <algorithm>
#include <cctype>
#include <thread>

#include "api_internal.h"

namespace harmony {
namespace {

const char *mining_instructions =
    "You keep a person's long-term memory up to date from one exchange with their assistant.\n"
    "facts: short, durable facts about the person worth knowing in later conversations: their "
    "background, preferences, tools, decisions, and ongoing projects. Skip anything about this one "
    "task only, and anything already in the profile.\n"
    "pages: detailed notes that belong on a memory page, such as a project's design, a decision "
    "and its reasons, a spec, a plan, or reference material the person will come back to. Use an "
    "existing page's id when the detail belongs there; give a new kebab-case id only when a topic "
    "has lasting detail and no page. Write the details as Markdown notes. Leave out small talk, "
    "one-off answers and general knowledge.\n"
    "Never include secrets or credentials. Answer with JSON only: {\"facts\": [{\"content\": "
    "\"...\", \"reason\": \"...\"}], \"pages\": [{\"id\": \"...\", \"title\": \"...\", "
    "\"summary\": \"one line\", \"details\": \"...\"}]}, with empty lists when there is nothing.";

std::string lowered(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}

json item_json(const MemoryEntry &entry) {
    return {{"id", entry.id},
            {"title", nullptr},
            {"content", entry.text},
            {"kind", "fact"},
            {"source", entry.source},
            {"reason", entry.reason.empty() ? json(nullptr) : json(entry.reason)},
            {"durability", entry.durability.empty() ? json(nullptr) : json(entry.durability)},
            {"createdAt", entry.created}};
}

json page_json(const MemoryPage &page, bool with_content) {
    json out = {{"id", page.id},
                {"title", page.title},
                {"summary", page.summary},
                {"createdAt", page.created},
                {"updatedAt", page.updated}};
    if (with_content) {
        out["content"] = page.content;
    }
    return out;
}

std::string conversation_text(const std::vector<StoredMessage> &path) {
    std::string text;
    for (const StoredMessage &stored : path) {
        if (stored.message.role == Role::User) {
            text += "User: " + stored.message.content + "\n\n";
        } else if (stored.message.role == Role::Assistant) {
            for (const Output &output : stored.message.outputs) {
                if (output.kind == Output::Kind::Text) {
                    text += "Assistant: " + output.text + "\n\n";
                }
            }
        }
    }
    return text.size() > 12000 ? text.substr(text.size() - 12000) : text;
}

Kten backfill_state(const std::string &status, int processed, int added, const std::string &error) {
    return Kten::object("Backfill")
        .set("status", status)
        .set("processed", processed)
        .set("added", added)
        .set("error", error)
        .set("updated", store_now());
}

}  // namespace

void record_memory_history(Store &store, const std::string &kind, const std::string &title,
                           const std::string &detail) {
    std::optional<Kten> current = store.setting("memory.history");
    std::vector<Kten> entries;
    if (current && current->is(Kten::Kind::List)) {
        entries = current->items();
    }
    entries.push_back(Kten::object("MemoryEdit")
                          .set("at", store_now())
                          .set("kind", kind)
                          .set("title", title)
                          .set("detail", detail));
    // Keep the last of a long trail so the history never grows without bound.
    constexpr std::size_t cap = 200;
    if (entries.size() > cap) {
        entries.erase(entries.begin(), entries.end() - cap);
    }
    store.set_setting("memory.history", Kten::list(std::move(entries)));
}

ModelRoute memory_route(ApiContext &context) {
    std::string workspace = local_project(context.store);
    ModelRoute route = context.workspace_route("memory", workspace);
    return route.empty() ? context.default_route(workspace) : route;
}

void MemoryMiner::mine_async(const std::string &conversation, const std::string &exchange) {
    std::optional<Conversation> owner = context_.store.conversation(conversation);
    // Mining runs on the model chosen for memory, else the plan's background model.
    ModelRoute route;
    if (owner && context_.entitled(entitlement::model_settings)) {
        route = context_.workspace_route("memory", owner->project);
    }
    if (owner && route.empty()) {
        std::tie(route.provider, route.model) = context_.accounts.background_model_for(context_.user);
    }
    if (route.empty() || exchange.size() < 40) {
        return;
    }
    std::thread([this, conversation, exchange, route] {
        if (mine(conversation, exchange, route) > 0) {
            context_.hub.publish(user_topic(), "memory_document_updated", json::object());
        }
    }).detach();
}

int MemoryMiner::mine(const std::string &conversation, const std::string &exchange,
                      const ModelRoute &route) {
    std::string profile = remembered(context_.store);
    std::string pages = memory_pages_index(context_.store);
    std::string answer = context_.ask(
        route, mining_instructions,
        "<profile>\n" + (profile.empty() ? "(none yet)" : profile) + "\n</profile>\n\n<pages>\n" +
            (pages.empty() ? "(none yet)" : pages) + "\n</pages>\n\n<exchange>\n" + exchange + "\n</exchange>");
    std::size_t open = answer.find('{');
    std::size_t close = answer.rfind('}');
    if (open == std::string::npos || close == std::string::npos || close < open) {
        return 0;
    }
    json found = json::parse(answer.substr(open, close - open + 1), nullptr, false);
    if (!found.is_object()) {
        return 0;
    }
    std::vector<std::string> known;
    for (const MemoryEntry &entry : context_.store.memories()) {
        known.push_back(lowered(entry.text));
    }
    int added = 0;
    for (const json &item : found.value("facts", json::array())) {
        std::string content = json_text(item, "content");
        if (content.size() < 8 || std::find(known.begin(), known.end(), lowered(content)) != known.end()) {
            continue;
        }
        MemoryEntry entry;
        entry.text = content;
        entry.reason = json_text(item, "reason");
        entry.source = conversation;
        if (context_.store.add_memory(entry)) {
            known.push_back(lowered(content));
            remember(content);
            ++added;
        }
    }
    for (const json &item : found.value("pages", json::array())) {
        if (update_page(json_text(item, "id"), json_text(item, "title"), json_text(item, "summary"),
                        json_text(item, "details"), route)) {
            ++added;
        }
    }
    return added;
}

json MemoryMiner::regenerate(const std::string &model) {
    ModelRoute route = model.empty() ? memory_route(context_) : ModelRoute{"", model};
    std::string facts;
    for (const MemoryEntry &entry : context_.store.memories()) {
        facts += "- " + entry.text + "\n";
    }
    std::optional<Kten> current = context_.store.setting("memory.document");
    std::string document = current ? current->text_or("document") : "";
    std::int64_t version = current ? current->int_or("version") : 0;
    if (facts.empty() && document.empty()) {
        return {{"document", ""}, {"version", version}};
    }
    std::string pages = memory_pages_index(context_.store);
    std::lock_guard<std::mutex> merging(merge_mutex_);
    std::string rebuilt = context_.ask(
        route,
        memory_document_system("You are given the CURRENT profile (authoritative: preserve it unless "
                               "a newer memory corrects it), the list of individual MEMORIES, and the "
                               "index of memory pages. Produce the UPDATED profile."),
        "<current_profile>\n" + (document.empty() ? "(none yet)" : document) +
            "\n</current_profile>\n\n<memories>\n" + (facts.empty() ? "(none)\n" : facts) +
            "</memories>\n\n<memory_pages>\n" + (pages.empty() ? "(none)\n" : pages) +
            "</memory_pages>\n\nReturn the updated comprehensive profile document.");
    if (rebuilt.empty()) {
        return nullptr;
    }
    write_document(rebuilt, "Rebuilt the profile from saved memories.");
    return {{"document", rebuilt}, {"version", version + 1}};
}

bool MemoryMiner::start_backfill(std::string &reason) {
    if (running_.exchange(true)) {
        reason = "already running";
        return false;
    }
    stop_ = false;
    ModelRoute route = memory_route(context_);
    std::thread([this, route] {
        Store &store = context_.store;
        int processed = 0;
        int added = 0;
        store.set_setting("memory.backfill", backfill_state("running", 0, 0, ""));
        for (const Conversation &conversation : store.all_conversations()) {
            if (stop_) {
                break;
            }
            std::string text = conversation_text(store.active_path(conversation.id));
            if (!text.empty()) {
                added += mine(conversation.id, text, route);
            }
            ++processed;
            store.set_setting("memory.backfill", backfill_state("running", processed, added, ""));
        }
        store.set_setting("memory.backfill",
                          backfill_state(stop_ ? "stopped" : "completed", processed, added, ""));
        context_.hub.publish(user_topic(), "memory_document_updated", json::object());
        running_ = false;
    }).detach();
    return true;
}

std::optional<HttpResponse> handle_memory_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts) {
    if (parts.size() < 3 || parts[1] != "harmony" || parts[2] != "memory") {
        return std::nullopt;
    }
    Store &store = context.store;
    const std::string &method = request.method;
    std::string rest = parts.size() > 3 ? parts[3] : "";
    std::optional<Kten> document = store.setting("memory.document");
    std::int64_t version = document ? document->int_or("version") : 0;

    if (rest.empty() && method == "GET") {
        json items = json::array();
        for (const MemoryEntry &entry : store.memories()) {
            items.push_back(item_json(entry));
        }
        json pages = json::array();
        for (const MemoryPage &page : store.memory_pages()) {
            pages.push_back(page_json(page, false));
        }
        std::int64_t manual = document ? document->int_or("manual_edited_at") : 0;
        std::int64_t updated = document ? document->int_or("updated_at") : 0;
        return ok_response({{"document", document ? document->text_or("document") : ""},
                            {"version", version},
                            {"manualEditedAt", manual ? json(manual) : json(nullptr)},
                            {"updatedAt", updated ? json(updated) : json(nullptr)},
                            {"items", items},
                            {"pages", pages}});
    }
    if (rest == "pages") {
        if (parts.size() == 4 && method == "GET") {
            json pages = json::array();
            for (const MemoryPage &page : store.memory_pages()) {
                pages.push_back(page_json(page, false));
            }
            return ok_response({{"pages", pages}});
        }
        if (parts.size() != 5) {
            return std::nullopt;
        }
        const std::string &id = parts[4];
        if (method == "GET") {
            std::optional<MemoryPage> page = store.memory_page(id);
            if (!page) {
                return error_response(404, "not_found", "No such memory page.");
            }
            return ok_response({{"page", page_json(*page, true)}});
        }
        if (method == "PUT") {
            json body = body_json(request);
            MemoryPage page;
            page.id = id;
            page.title = json_text(body, "title");
            page.summary = json_text(body, "summary");
            page.content = json_text(body, "content");
            bool existed = store.memory_page(id).has_value();
            std::optional<MemoryPage> saved = store.save_memory_page(page);
            if (!saved) {
                return error_response(500, "store_failed", "The page could not be saved.");
            }
            record_memory_history(store, "page", saved->title,
                                  existed ? "Edited the page by hand." : "Created the page by hand.");
            context.hub.publish(user_topic(), "memory_document_updated", json::object());
            return ok_response({{"page", page_json(*saved, true)}});
        }
        if (method == "DELETE") {
            std::optional<MemoryPage> page = store.memory_page(id);
            bool deleted = store.delete_memory_page(id);
            if (deleted) {
                record_memory_history(store, "page", page ? page->title : id, "Deleted the page.");
            }
            context.hub.publish(user_topic(), "memory_document_updated", json::object());
            return ok_response({{"deleted", deleted}});
        }
    }
    if (rest.empty() && method == "PUT") {
        std::int64_t now = store_now();
        store.set_setting("memory.document", Kten::object("Document")
                                                 .set("document", json_text(body_json(request), "document"))
                                                 .set("version", version + 1)
                                                 .set("manual_edited_at", now)
                                                 .set("updated_at", now));
        record_memory_history(store, "profile", "", "Edited the document by hand.");
        context.hub.publish(user_topic(), "memory_document_updated", json::object());
        return ok_response({{"version", version + 1}});
    }
    if (rest == "history" && method == "GET") {
        std::optional<Kten> hist = store.setting("memory.history");
        json entries = json::array();
        if (hist && hist->is(Kten::Kind::List)) {
            const std::vector<Kten> &items = hist->items();
            // Newest first, so the review reads top-down.
            for (auto it = items.rbegin(); it != items.rend(); ++it) {
                std::string title = it->text_or("title");
                entries.push_back({{"at", it->int_or("at")},
                                   {"kind", it->text_or("kind")},
                                   {"title", title.empty() ? json(nullptr) : json(title)},
                                   {"detail", it->text_or("detail")}});
            }
        }
        return ok_response({{"entries", entries}});
    }
    if (rest == "regenerate" && method == "POST") {
        json regenerated = context.miner.regenerate(json_text(body_json(request), "model"));
        if (regenerated.is_null()) {
            return error_response(503, "unavailable", "The model did not answer.");
        }
        return ok_response(regenerated);
    }
    if (rest == "export" && method == "GET") {
        std::string format = request.param("format") == "markdown" ? "markdown" : "yaml";
        bool redact = request.param("redact") == "true";
        std::string out;
        if (format == "markdown") {
            out = "# Memory\n\n" + (document ? document->text_or("document") : "") + "\n\n## Items\n\n";
        } else {
            out = "memories:\n";
        }
        for (const MemoryEntry &entry : store.memories()) {
            std::string text = entry.text;
            out += format == "markdown" ? "- " + text + "\n" : "  - " + json(text).dump() + "\n";
        }
        return ok_response({{"format", format}, {"redacted", redact}, {"export", out}});
    }
    if (rest == "items" && parts.size() == 5 && method == "DELETE") {
        bool deleted = store.delete_memory(parts[4]);
        context.hub.publish(user_topic(), "memory_item_deleted", {{"id", parts[4]}});
        return ok_response({{"deleted", deleted}});
    }
    if (rest == "backfill") {
        if (parts.size() == 5 && parts[4] == "stop" && method == "POST") {
            context.miner.stop_backfill();
            return ok_response({{"stopped", true}});
        }
        if (method == "POST") {
            std::string reason;
            bool started = context.miner.start_backfill(reason);
            return ok_response({{"started", started}, {"reason", reason.empty() ? json(nullptr) : json(reason)}});
        }
        if (method == "GET") {
            std::optional<Kten> state = store.setting("memory.backfill");
            if (!state) {
                return ok_response({{"state", nullptr}});
            }
            std::string error = state->text_or("error");
            return ok_response({{"state",
                                 {{"status", state->text_or("status")},
                                  {"processedSessions", state->int_or("processed")},
                                  {"memoriesAdded", state->int_or("added")},
                                  {"error", error.empty() ? json(nullptr) : json(error)},
                                  {"updatedAt", state->int_or("updated")}}}});
        }
    }
    return std::nullopt;
}

}  // namespace harmony
