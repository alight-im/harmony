// Artifacts: documents, pages, and code the model writes as a whole, kept
// apart from the reply so the person can open, save, and revisit them. The
// model makes them through two tools offered on API turns.

#include <algorithm>

#include "api_internal.h"
#include "harmony/tools.h"

namespace harmony {
namespace {

const char *artifact_types[] = {"html", "react", "svg", "mermaid", "markdown", "code", "text"};

const char *create_schema = R"({
  "type": "object",
  "properties": {
    "identifier": {"type": "string", "description": "A short kebab-case name, unique in this conversation."},
    "title": {"type": "string"},
    "type": {"type": "string", "enum": ["html", "react", "svg", "mermaid", "markdown", "code", "text"]},
    "language": {"type": "string", "description": "The programming language, for type code."},
    "content": {"type": "string", "description": "The whole artifact."}
  },
  "required": ["identifier", "title", "type", "content"]
})";

const char *update_schema = R"({
  "type": "object",
  "properties": {
    "identifier": {"type": "string", "description": "The identifier the artifact was created with."},
    "content": {"type": "string", "description": "The whole new content."},
    "title": {"type": "string"}
  },
  "required": ["identifier", "content"]
})";

std::string known_type(const std::string &type) {
    for (const char *known : artifact_types) {
        if (type == known) {
            return type;
        }
    }
    return "text";
}

json artifact_json(const std::string &id, const Kten &record) {
    std::string language = record.text_or("language");
    std::string conversation = record.text_or("conversation");
    std::string message = record.text_or("message");
    return {{"id", id},
            {"identifier", record.text_or("identifier")},
            {"title", record.text_or("title")},
            {"type", record.text_or("type")},
            {"language", language.empty() ? json(nullptr) : json(language)},
            {"content", record.text_or("content")},
            {"version", record.int_or("version", 1)},
            {"workspaceId", record.text_or("workspace")},
            {"conversationId", conversation.empty() ? json(nullptr) : json(conversation)},
            {"messageId", message.empty() ? json(nullptr) : json(message)},
            {"createdAt", record.int_or("created")},
            {"updatedAt", record.int_or("updated")}};
}

ToolResult failure(const ToolCall &call, const std::string &error) {
    ToolResult result;
    result.call_id = call.id;
    result.name = call.name;
    result.error = error;
    result.failed = true;
    return result;
}

}  // namespace

TurnTools artifact_tools(ApiContext &context, const std::string &workspace,
                         const std::string &conversation) {
    TurnTools tools;
    tools.definitions = {
        {"create_artifact",
         "Create an artifact: a self-contained document, web page, diagram, or program the person "
         "will want to open, copy, or save on its own. Use it for substantial content, not for "
         "short answers.",
         create_schema},
        {"update_artifact", "Replace the content of an artifact made earlier in this conversation.",
         update_schema},
    };
    Store *store = &context.store;
    tools.run = [store, workspace, conversation](const ToolCall &call) -> std::optional<ToolResult> {
        if (call.name != "create_artifact" && call.name != "update_artifact") {
            return std::nullopt;
        }
        std::string identifier = arg_text(call.input, "identifier");
        std::string content = arg_text(call.input, "content");
        if (identifier.empty() || content.empty()) {
            return failure(call, "identifier and content are required");
        }
        std::string id;
        std::optional<Kten> existing;
        for (auto &[key, record] : store->settings_with_prefix("artifact.")) {
            if (record.text_or("conversation") == conversation &&
                record.text_or("identifier") == identifier) {
                id = key.substr(9);
                existing = record;
            }
        }
        if (call.name == "update_artifact" && !existing) {
            return failure(call, "no artifact named " + identifier + " in this conversation");
        }
        std::int64_t now = store_now();
        std::string title = arg_text(call.input, "title");
        std::string type = arg_text(call.input, "type");
        std::string language = arg_text(call.input, "language");
        std::int64_t version = 1;
        std::int64_t created = now;
        if (existing) {
            title = title.empty() ? existing->text_or("title") : title;
            type = type.empty() ? existing->text_or("type") : type;
            language = language.empty() ? existing->text_or("language") : language;
            version = existing->int_or("version", 1) + 1;
            created = existing->int_or("created", now);
        } else {
            id = store_new_id();
        }
        type = known_type(type);
        if (title.empty()) {
            title = identifier;
        }
        Kten record = Kten::object("Artifact")
                          .set("identifier", identifier)
                          .set("title", title)
                          .set("type", type)
                          .set("language", language)
                          .set("content", content)
                          .set("version", version)
                          .set("workspace", workspace)
                          .set("conversation", conversation)
                          .set("created", created)
                          .set("updated", now);
        if (!store->set_setting("artifact." + id, record)) {
            return failure(call, "the artifact could not be saved");
        }
        ToolResult result;
        result.call_id = call.id;
        result.name = call.name;
        result.output = json{{"artifactId", id},
                             {"identifier", identifier},
                             {"title", title},
                             {"type", type},
                             {"version", version}}
                            .dump();
        return result;
    };
    return tools;
}

std::optional<HttpResponse> handle_artifact_routes(ApiContext &context, const HttpRequest &request,
                                                   const std::vector<std::string> &parts) {
    if (parts.size() < 2 || parts[1] != "artifacts" || request.method != "GET") {
        return std::nullopt;
    }
    if (parts.size() == 3) {
        std::optional<Kten> record =
            store_valid_id(parts[2]) ? context.store.setting("artifact." + parts[2]) : std::nullopt;
        if (!record) {
            return error_response(404, "not_found", "No such artifact.");
        }
        return ok_response({{"artifact", artifact_json(parts[2], *record)}});
    }
    if (parts.size() != 2) {
        return std::nullopt;
    }
    std::int64_t before = std::atoll(request.param("before").c_str());
    int limit = std::max(1, std::min(200, std::atoi(request.param("limit").c_str())));
    if (request.param("limit").empty()) {
        limit = 60;
    }
    std::vector<std::pair<std::string, Kten>> all = context.store.settings_with_prefix("artifact.");
    std::sort(all.begin(), all.end(), [](const auto &a, const auto &b) {
        return a.second.int_or("updated") > b.second.int_or("updated");
    });
    json items = json::array();
    json next = nullptr;
    for (const auto &[key, record] : all) {
        if (before > 0 && record.int_or("updated") >= before) {
            continue;
        }
        if (static_cast<int>(items.size()) == limit) {
            next = items.back()["updatedAt"];
            break;
        }
        items.push_back(artifact_json(key.substr(9), record));
    }
    return ok_response({{"items", items}, {"nextCursor", next}});
}

}  // namespace harmony
