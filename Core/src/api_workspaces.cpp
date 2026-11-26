// Projects, their pages, their conversations, and the messages in them.

#include "api_internal.h"

namespace harmony {
namespace {

HttpResponse not_found(const std::string &what) {
    return error_response(404, "not_found", what + " was not found.");
}

std::string last_reply(const std::vector<StoredMessage> &path) {
    for (auto it = path.rbegin(); it != path.rend(); ++it) {
        if (it->message.role == Role::Assistant) {
            for (const Output &output : it->message.outputs) {
                if (output.kind == Output::Kind::Text && !output.text.empty()) {
                    return output.text;
                }
            }
        }
    }
    return "";
}

json state_json(const std::optional<Kten> &state) {
    return {
        {"document", state ? state->text_or("document") : ""},
        {"version", state ? state->int_or("version") : 0},
        {"manualEditedAt", state && state->int_or("manual_edited_at") ? json(state->int_or("manual_edited_at")) : json(nullptr)},
        {"updatedAt", state && state->int_or("updated_at") ? json(state->int_or("updated_at")) : json(nullptr)},
    };
}

Kten state_kten(const std::string &document, std::int64_t version, std::int64_t manual) {
    return Kten::object("Document")
        .set("document", document)
        .set("version", version)
        .set("manual_edited_at", manual)
        .set("updated_at", store_now());
}

std::optional<HttpResponse> project_state(ApiContext &context, const HttpRequest &request,
                                          const std::string &workspace, bool regenerate) {
    std::string key = "state." + workspace;
    std::optional<Kten> current = context.store.setting(key);
    std::int64_t version = current ? current->int_or("version") : 0;
    if (regenerate && request.method == "POST") {
        std::optional<Project> project = context.store.project(workspace);
        if (!project) {
            return not_found("The project");
        }
        std::string notes = "Project: " + project->name + "\nGoal: " + project->instructions + "\n";
        int count = 0;
        for (const Conversation &conversation : context.store.conversations(workspace)) {
            if (count++ == 12) {
                break;
            }
            std::string reply = last_reply(context.store.active_path(conversation.id));
            notes += "\nConversation \"" + conversation.title + "\":\n" + reply.substr(0, 1500) + "\n";
        }
        std::string model = json_text(body_json(request), "model");
        ModelRoute route = model.empty() ? context.default_route(workspace) : ModelRoute{"", model};
        std::string document = context.ask(
            route,
            "Write the canonical state of this project as a short Markdown document: goal, what is "
            "decided, what is done, what is open. Only facts from the notes.",
            notes);
        if (document.empty()) {
            return error_response(503, "unavailable", "The model did not answer.");
        }
        context.store.set_setting(key, state_kten(document, version + 1, 0));
        return ok_response({{"document", document}, {"version", version + 1}});
    }
    if (request.method == "PUT") {
        std::string document = json_text(body_json(request), "document");
        context.store.set_setting(key, state_kten(document, version + 1, store_now()));
        return ok_response({{"version", version + 1}});
    }
    if (request.method == "GET") {
        return ok_response(state_json(current));
    }
    return std::nullopt;
}

std::optional<HttpResponse> pages(ApiContext &context, const HttpRequest &request,
                                  const std::string &workspace, const std::string &page_id) {
    Store &store = context.store;
    json body = body_json(request);
    auto apply = [&](WorkspacePage &page) {
        if (body.contains("title") && body["title"].is_string()) {
            page.title = body["title"];
        }
        if (body.contains("section") && body["section"].is_string()) {
            page.section = body["section"];
        }
        if (body.contains("icon") && body["icon"].is_string()) {
            page.icon = body["icon"];
        }
        if (body.contains("parentPageId") && body["parentPageId"].is_string()) {
            page.parent = body["parentPageId"];
        }
        if (body.contains("blocks") && body["blocks"].is_array()) {
            page.blocks = body["blocks"].dump();
        }
    };
    if (page_id.empty() && request.method == "GET") {
        json items = json::array();
        for (const WorkspacePage &page : store.pages(workspace)) {
            items.push_back(page_json(page));
        }
        return ok_response({{"items", items}});
    }
    if (page_id.empty() && request.method == "POST") {
        WorkspacePage page;
        page.project = workspace;
        page.section = "pages";
        page.order = static_cast<double>(store.pages(workspace).size());
        apply(page);
        std::optional<WorkspacePage> created = store.create_page(page);
        if (!created) {
            return not_found("The project");
        }
        context.hub.publish(list_topic(workspace), "workspace_page_created", page_json(*created));
        return ok_response(page_json(*created));
    }
    for (WorkspacePage page : store.pages(workspace)) {
        if (page.id != page_id) {
            continue;
        }
        if (request.method == "PATCH") {
            apply(page);
            store.update_page(page);
            for (const WorkspacePage &updated : store.pages(workspace)) {
                if (updated.id == page_id) {
                    context.hub.publish(list_topic(workspace), "workspace_page_updated", page_json(updated));
                    return ok_response(page_json(updated));
                }
            }
        }
        if (request.method == "DELETE") {
            store.delete_page(page_id);
            context.hub.publish(list_topic(workspace), "workspace_page_deleted", {{"id", page_id}});
            return ok_response({{"deleted", true}});
        }
    }
    return not_found("The page");
}

std::optional<HttpResponse> conversation_routes(ApiContext &context, const HttpRequest &request,
                                                const std::string &workspace,
                                                const std::vector<std::string> &rest,
                                                const std::string &base_url) {
    Store &store = context.store;
    const std::string &method = request.method;
    if (rest.empty()) {
        if (method == "GET") {
            // A page of the most recent chats, older ones through `before`, with
            // the pinned ones apart. Thousands of chats at once, as an import
            // brings, stall the apps.
            std::int64_t before = std::atoll(request.param("before").c_str());
            int limit = request.param("limit").empty() ? 200 : std::atoi(request.param("limit").c_str());
            limit = std::clamp(limit, 1, 1000);
            json items = json::array();
            json next = nullptr;
            std::vector<Conversation> all = store.conversations(workspace);
            for (const Conversation &conversation : all) {
                if (before > 0 && conversation.updated >= before) {
                    continue;
                }
                if (static_cast<int>(items.size()) == limit) {
                    next = items.back()["updatedAt"];
                    break;
                }
                items.push_back(conversation_json(conversation, context.runner.running(conversation.id)));
            }
            json pinned = json::array();
            for (const Conversation &conversation : store.pinned_conversations(workspace)) {
                pinned.push_back(conversation_json(conversation, context.runner.running(conversation.id)));
            }
            return ok_response({{"items", items}, {"pinned", pinned}, {"nextCursor", next}, {"total", all.size()}});
        }
        if (method == "POST") {
            json body = body_json(request);
            ModelRoute route = route_from_json(body.value("modelRoute", json()));
            if (route.empty()) {
                route = context.default_route(workspace);
            }
            std::string title = json_text(body, "title");
            std::optional<Conversation> created =
                store.create_conversation(workspace, title.empty() ? "New chat" : title, route.model);
            if (!created) {
                return not_found("The project");
            }
            created->provider = route.provider;
            created->reasoning = json_text(body, "thinkingVariant");
            store.update_conversation(*created);
            json dto = conversation_json(*created, false);
            context.hub.publish(list_topic(workspace), "conversation_created", dto);
            return ok_response(dto);
        }
        return std::nullopt;
    }

    const std::string &id = rest[0];
    std::optional<Conversation> conversation = store.conversation(id);
    if (!conversation) {
        return not_found("The conversation");
    }
    std::string project = conversation->project;
    auto updated_json = [&]() {
        std::optional<Conversation> latest = store.conversation(id);
        return conversation_json(latest ? *latest : *conversation, context.runner.running(id));
    };

    if (rest.size() == 1) {
        if (method == "GET") {
            return ok_response(updated_json());
        }
        if (method == "PATCH") {
            json body = body_json(request);
            if (body.contains("title") && body["title"].is_string()) {
                conversation->title = body["title"];
            }
            if (body.contains("pin") && body["pin"].is_boolean()) {
                conversation->pinned_at = body["pin"].get<bool>() ? store_now() : 0;
            }
            if (body.contains("archive") && body["archive"].is_boolean()) {
                conversation->archived_at = body["archive"].get<bool>() ? store_now() : 0;
            }
            ModelRoute route = route_from_json(body.value("modelRoute", json()));
            if (!route.empty()) {
                conversation->provider = route.provider;
                conversation->model = route.model;
            }
            if (std::string reasoning = json_text(body, "thinkingVariant"); !reasoning.empty()) {
                conversation->reasoning = reasoning;
            }
            // A model picked in a chat is also what new chats start with.
            if (!route.empty()) {
                context.set_home(route, conversation->reasoning);
            }
            std::string moved_to = json_text(body, "workspaceId");
            if (!moved_to.empty()) {
                conversation->project = moved_to;
            }
            store.update_conversation(*conversation);
            json dto = updated_json();
            if (!moved_to.empty() && moved_to != project) {
                context.hub.publish(list_topic(project), "conversation_deleted", {{"id", id}});
                context.hub.publish(list_topic(moved_to), "conversation_created", dto);
            } else {
                context.hub.publish(list_topic(project), "conversation_updated", dto);
            }
            return ok_response(dto);
        }
        if (method == "DELETE") {
            context.runner.stop(id);
            store.delete_conversation(id);
            store.remove_setting(context_setting(id));
            context.hub.publish(list_topic(project), "conversation_deleted", {{"id", id}});
            return ok_response({{"deleted", true}});
        }
        return std::nullopt;
    }

    const std::string &what = rest[1];
    if (what == "messages" && rest.size() == 2 && method == "GET") {
        json items = display_messages(store.active_path(id), id, base_url);
        // With `limit`, only the newest messages, counted in units: a message
        // of the person's is one, and each text of a reply (every commentary
        // between tool calls, and the answer) is one. With `from`, everything
        // from that message on, and `limit` more units before it. Long chats
        // open fast, the apps load earlier messages as they scroll up, and a
        // refresh never drops what they already show.
        int limit = std::atoi(request.param("limit").c_str());
        std::string from = request.param("from");
        std::size_t end = items.size();
        if (!from.empty()) {
            for (std::size_t index = 0; index < items.size(); ++index) {
                if (items[index].value("id", "") == from) {
                    end = index;
                    break;
                }
            }
            if (end == items.size()) {
                limit = std::max(limit, 150);
            }
        }
        if (from.empty() && limit <= 0) {
            return ok_response({{"items", items}, {"hasEarlier", false}});
        }
        std::size_t start = end;
        int units = 0;
        while (start > 0 && limit > 0) {
            const json &item = items[start - 1];
            int cost = 1;
            if (item.value("role", "") == "assistant") {
                int texts = 0;
                for (const json &part : item["metadata"].value("parts", json::array())) {
                    texts += part.value("type", "") == "text" ? 1 : 0;
                }
                cost = std::max(1, texts);
            }
            // Stop at a reply, so a page begins with the message a reply answers.
            if (units + cost > limit && units > 0 && item.value("role", "") != "user") {
                break;
            }
            units += cost;
            --start;
        }
        json page = json::array();
        for (std::size_t index = start; index < items.size(); ++index) {
            page.push_back(std::move(items[index]));
        }
        return ok_response({{"items", page}, {"hasEarlier", start > 0}});
    }
    if (what == "messages" && rest.size() == 2 && method == "POST") {
        json body = body_json(request);
        Message message = user_message(json_text(body, "content"));
        if (json_text(body, "role") == "assistant") {
            Output text;
            text.text = message.content;
            message = assistant_message({text});
        }
        std::optional<StoredMessage> stored = store.append_message(id, conversation->leaf, message, "");
        if (!stored) {
            return error_response(500, "store_failed", "The message could not be saved.");
        }
        return ok_response(display_messages({*stored}, id, base_url).at(0));
    }
    if (what == "messages" && rest.size() == 3 && rest[2] == "version-groups" && method == "GET") {
        return ok_response({{"items", version_groups(store.messages(id))}});
    }
    if (what == "branches" && rest.size() == 2 && method == "GET") {
        return ok_response({{"items", display_messages(store.active_path(id), id, base_url)}});
    }
    if (what == "branches" && rest.size() == 4 && rest[3] == "activate" && method == "POST") {
        if (!store.select_branch(id, rest[2])) {
            return not_found("The branch");
        }
        json dto = updated_json();
        context.hub.publish(list_topic(project), "conversation_updated",
                            {{"id", id}, {"activeBranchId", dto["activeBranchId"]}});
        return ok_response(dto);
    }
    if (what == "context" && rest.size() == 2 && method == "GET") {
        return ok_response(context.runner.context_usage(id));
    }
    if (what == "read" && method == "POST") {
        conversation->read_at = store_now();
        store.update_conversation(*conversation);
        context.hub.publish(list_topic(project), "conversation_updated", {{"id", id}, {"unread", false}});
        return ok_response(json::object());
    }
    if (what == "chat" && rest.size() == 3 && rest[2] == "stop" && method == "POST") {
        context.runner.stop(id);
        return ok_response(json::object());
    }
    return std::nullopt;
}

}  // namespace

std::optional<HttpResponse> handle_workspace_routes(ApiContext &context, const HttpRequest &request,
                                                    const std::vector<std::string> &parts,
                                                    const std::string &base_url) {
    Store &store = context.store;
    if (parts.size() == 2 && parts[1] == "projects") {
        if (request.method == "GET") {
            json items = json::array();
            for (const Project &project : store.projects()) {
                if (is_work_project(store, project.id)) {
                    continue;
                }
                items.push_back(project_json(project, context.workspace_route("chat", project.id)));
            }
            return ok_response({{"items", items}});
        }
        if (request.method == "POST") {
            json body = body_json(request);
            std::string title = json_text(body, "title");
            std::optional<Project> created =
                store.create_project(title.empty() ? "Untitled project" : title, json_text(body, "goal"));
            if (!created) {
                return error_response(500, "store_failed", "The project could not be saved.");
            }
            json dto = project_json(*created, {});
            context.hub.publish(user_topic(), "project_created", dto);
            return ok_response(dto);
        }
    }
    if (parts.size() < 4 || parts[1] != "workspaces") {
        return std::nullopt;
    }
    const std::string &workspace = parts[2];
    const std::string &area = parts[3];
    if (area == "pages") {
        return pages(context, request, workspace, parts.size() > 4 ? parts[4] : "");
    }
    if (area == "conversations") {
        return conversation_routes(context, request, workspace,
                                   std::vector<std::string>(parts.begin() + 4, parts.end()), base_url);
    }
    if (area == "project-state") {
        return project_state(context, request, workspace, parts.size() > 4 && parts[4] == "regenerate");
    }
    for (const char *kind : {"title", "memory", "fallback"}) {
        if (area == std::string(kind) + "-model-route" && request.method == "PATCH") {
            ModelRoute route = route_from_json(body_json(request));
            store.set_setting(std::string("route.") + kind + "." + workspace, route_kten(route));
            std::string field = std::string(kind) + "ModelRoute";
            context.hub.publish(list_topic(workspace), "workspace_settings_updated",
                                {{"workspaceId", workspace}, {field, route_json(route)}});
            return ok_response(json::object());
        }
    }
    return std::nullopt;
}

}  // namespace harmony
