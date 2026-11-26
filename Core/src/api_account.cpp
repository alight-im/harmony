// The person's account: who they are, their settings, the models they can
// pick, and what they keep across conversations.

#include <algorithm>

#include "api_internal.h"
#include "gateway_http.h"

namespace harmony {
namespace {

// Claude subscription quota, read from the Harmony gateway, which probes each
// OAuth key it holds.
json claude_quota(const ApiContext &context, bool refresh) {
    json empty = {{"keys", json::array()}, {"configured", false}, {"fetchedAt", nullptr}};
    if (context.keys.gateway.empty()) {
        return empty;
    }
    auto found = context.keys.base_urls.find("gateway");
    std::string base = found == context.keys.base_urls.end() || found->second.empty()
                           ? "https://127.0.0.1:8787/v1"
                           : found->second;
    HttpResult result = http_get(base + "/quota" + (refresh ? "?refresh=1" : ""),
                                 {"Authorization: Bearer " + context.keys.gateway}, 30);
    json parsed = json::parse(result.body, nullptr, false);
    if (result.status != 200 || !parsed.is_object() || !parsed["keys"].is_array()) {
        return empty;
    }
    parsed["configured"] = !parsed["keys"].empty();
    return parsed;
}

std::vector<std::string> favorites(const Store &store) {
    std::vector<std::string> out;
    if (std::optional<Kten> list = store.setting("favorites")) {
        for (const Kten &item : list->items()) {
            out.push_back(item.as_text());
        }
    }
    return out;
}

// A favorite's thinking level and subtitle, keyed by "provider:model".
json favorite_presets(const Store &store) {
    const std::string prefix = "favorite.";
    json presets = json::object();
    for (const auto &[key, value] : store.settings_with_prefix(prefix)) {
        presets[key.substr(prefix.size())] = {{"thinkingVariant", value.text_or("thinkingVariant")},
                                              {"subtitle", value.text_or("subtitle")}};
    }
    return presets;
}

// Saves the fields `body` carries over the favorite's saved ones.
json save_favorite_preset(Store &store, const std::string &key, const json &body) {
    std::optional<Kten> saved = store.setting("favorite." + key);
    auto field = [&](const char *name) {
        return body.contains(name) ? json_text(body, name) : saved ? saved->text_or(name) : std::string();
    };
    json preset = {{"thinkingVariant", field("thinkingVariant")}, {"subtitle", field("subtitle")}};
    store.set_setting("favorite." + key, Kten::object("Favorite")
                                             .set("thinkingVariant", preset["thinkingVariant"].get<std::string>())
                                             .set("subtitle", preset["subtitle"].get<std::string>()));
    return preset;
}

json library_items(ApiContext &context, const HttpRequest &request, const std::string &base_url) {
    std::int64_t before = std::atoll(request.param("before").c_str());
    int limit = request.param("limit").empty() ? 60 : std::max(1, std::atoi(request.param("limit").c_str()));
    std::vector<std::pair<std::string, Kten>> files = context.store.settings_with_prefix("file.");
    std::sort(files.begin(), files.end(), [](const auto &a, const auto &b) {
        return a.second.int_or("created") > b.second.int_or("created");
    });
    json items = json::array();
    json next = nullptr;
    for (const auto &[key, record] : files) {
        std::int64_t created = record.int_or("created");
        if (before > 0 && created >= before) {
            continue;
        }
        if (static_cast<int>(items.size()) == limit) {
            next = items.back()["createdAt"];
            break;
        }
        std::string id = key.substr(5);
        std::string mime = record.text_or("mime");
        std::string conversation = record.text_or("conversation");
        std::string message = record.text_or("message");
        items.push_back({
            {"id", id},
            {"filename", record.text_or("filename")},
            {"mimeType", mime},
            {"kind", mime.rfind("image/", 0) == 0 ? "image" : "file"},
            {"size", record.int_or("size")},
            {"createdAt", created},
            {"source", "upload"},
            {"workspaceId", record.text_or("workspace")},
            {"conversationId", conversation.empty() ? json(nullptr) : json(conversation)},
            {"messageId", message.empty() ? json(nullptr) : json(message)},
            {"url", base_url + "/api/files/" + id},
        });
    }
    return {{"items", items}, {"nextCursor", next}};
}

// Links each uploaded file to the message that carried it, for files sent
// before messages recorded that.
json library_backfill(Store &store) {
    int inserted = 0;
    int scanned = 0;
    std::vector<Conversation> conversations = store.all_conversations();
    for (const Conversation &conversation : conversations) {
        for (const StoredMessage &stored : store.messages(conversation.id)) {
            for (const Attachment &attachment : stored.message.attachments) {
                ++scanned;
                std::optional<Kten> record = store.setting("file." + attachment.id);
                if (!record || !record->text_or("message").empty()) {
                    continue;
                }
                if (store.set_setting("file." + attachment.id, with_file_message(*record, stored.id))) {
                    ++inserted;
                }
            }
        }
    }
    return {{"inserted", inserted}, {"scanned", scanned}, {"sessions", conversations.size()}};
}

}  // namespace

Kten with_file_message(const Kten &record, const std::string &message) {
    Kten out = Kten::object(record.tag());
    for (const KtenField &field : record.fields()) {
        if (field.name != "message") {
            out.set(field.name, field.value);
        }
    }
    out.set("message", message);
    return out;
}

std::optional<HttpResponse> handle_account_routes(ApiContext &context, const HttpRequest &request,
                                                  const std::vector<std::string> &parts) {
    Store &store = context.store;
    const std::string &method = request.method;
    std::string path;
    for (std::size_t index = 1; index < parts.size(); ++index) {
        path += "/" + parts[index];
    }

    if (path == "/me" && method == "GET") {
        return ok_response({{"id", "local"}, {"email", "local@harmony"}, {"name", "Local"}});
    }
    if (path == "/harmony/bootstrap") {
        std::string workspace = local_project(store);
        if (workspace.empty()) {
            return error_response(500, "store_failed", "The local project could not be created.");
        }
        std::string work = work_project(store);
        return ok_response({
            {"workspaceId", workspace},
            {"workWorkspaceId", work},
            {"modelRoute", route_json(context.default_route(workspace))},
            {"thinkingVariant", context.home_reasoning()},
            {"titleModelRoute", route_json(context.workspace_route("title", workspace))},
            {"memoryModelRoute", route_json(context.workspace_route("memory", workspace))},
            {"fallbackModelRoute", route_json(context.workspace_route("fallback", workspace))},
        });
    }
    if (path == "/harmony/home-model" && method == "PATCH") {
        json body = body_json(request);
        context.set_home(route_from_json(body), json_text(body, "thinkingVariant"));
        return ok_response(json::object());
    }
    if (path == "/harmony/providers" && method == "GET") {
        return ok_response(context.accounts.allowed_providers(context.user, context.catalog.providers()));
    }
    if (path == "/harmony/favorites" && method == "GET") {
        return ok_response({{"favorites", favorites(store)}, {"presets", favorite_presets(store)}});
    }
    if (path == "/harmony/favorites/preset" && method == "PATCH") {
        json body = body_json(request);
        std::string key = json_text(body, "modelKey");
        std::vector<std::string> list = favorites(store);
        if (std::find(list.begin(), list.end(), key) == list.end()) {
            return error_response(404, "not_found", "This model is not a favorite.");
        }
        json preset = save_favorite_preset(store, key, body);
        preset["modelKey"] = key;
        context.hub.publish(user_topic(), "favorite_updated", preset);
        return ok_response(preset);
    }
    if (path == "/harmony/favorites/toggle" && method == "POST") {
        json body = body_json(request);
        std::string key = json_text(body, "modelKey");
        std::vector<std::string> list = favorites(store);
        auto found = std::find(list.begin(), list.end(), key);
        bool favorited = found == list.end();
        if (favorited) {
            list.push_back(key);
        } else {
            list.erase(found);
        }
        Kten saved = Kten::list();
        for (const std::string &item : list) {
            saved.push(Kten::text(item));
        }
        store.set_setting("favorites", saved);
        json event = {{"modelKey", key}, {"favorited", favorited}};
        if (favorited) {
            event.update(save_favorite_preset(store, key, body));
        } else {
            store.remove_setting("favorite." + key);
        }
        context.hub.publish(user_topic(), "favorite_toggled", event);
        return ok_response(event);
    }
    if (path == "/server/runs" && method == "GET") {
        return ok_response({{"active", context.runner.active()}});
    }
    if (path == "/quota" && method == "GET") {
        return ok_response(claude_quota(context, request.param("refresh") == "1"));
    }
    if (path == "/harmony/preferences") {
        if (method == "GET") {
            std::optional<Kten> saved = store.setting("preferences");
            std::int64_t updated = saved ? saved->int_or("updated") : 0;
            return ok_response({{"content", saved ? saved->text_or("content") : ""},
                                {"updatedAt", updated ? json(updated) : json(nullptr)}});
        }
        if (method == "PUT") {
            std::string content = json_text(body_json(request), "content");
            std::int64_t now = store_now();
            store.set_setting("preferences", Kten::object("Preferences").set("content", content).set("updated", now));
            context.hub.publish(user_topic(), "preferences_updated", {{"content", content}, {"updatedAt", now}});
            return ok_response({{"saved", true}});
        }
    }
    if (path == "/library" && method == "GET") {
        return ok_response(library_items(context, request, base_url_of(request.header("host"))));
    }
    if (path == "/library/backfill" && method == "POST") {
        return ok_response(library_backfill(store));
    }
    return std::nullopt;
}

}  // namespace harmony
