#include <utility>

#include "api_internal.h"

namespace harmony {
namespace {

json optional_time(std::int64_t value) {
    return value > 0 ? json(value) : json(nullptr);
}

std::string attachment_kind(const std::string &mime) {
    if (mime.rfind("image/", 0) == 0) {
        return "image";
    }
    return "file";
}

json tool_input(const std::string &input) {
    json parsed = json::parse(input, nullptr, false);
    return parsed.is_discarded() ? json(input) : parsed;
}

// One reply: every assistant and tool message between two of the person's.
struct Reply {
    const StoredMessage *first = nullptr;
    std::string content;
    std::string thinking;
    json parts = json::array();
    // Images and files the reply carries, such as pictures it generated.
    std::vector<std::pair<std::string, Attachment>> attachments;

    void add(const StoredMessage &stored) {
        if (!first) {
            first = &stored;
        }
        for (const Attachment &attachment : stored.message.attachments) {
            attachments.emplace_back(stored.id, attachment);
        }
        if (stored.message.role == Role::Tool) {
            for (const ToolResult &result : stored.message.results) {
                for (json &part : parts) {
                    if (part["type"] == "tool" && part.value("callId", "") == result.call_id) {
                        if (result.failed) {
                            part["error"] = result.error;
                        } else {
                            part["output"] = result.output;
                        }
                    }
                }
            }
            return;
        }
        for (const Output &output : stored.message.outputs) {
            if (output.kind == Output::Kind::Reason) {
                thinking += output.text;
            } else if (output.kind == Output::Kind::Text) {
                if (!content.empty()) {
                    content += "\n\n";
                }
                content += output.text;
                parts.push_back({{"type", "text"}, {"text", output.text}});
            } else {
                parts.push_back({{"type", "tool"},
                                 {"toolName", output.call.name},
                                 {"callId", output.call.id},
                                 {"input", tool_input(output.call.input)}});
            }
        }
    }

    json dto(const std::string &conversation, const std::string &group, const std::string &base_url) const {
        json metadata = {{"parts", parts}, {"retryGroupId", group}};
        if (!attachments.empty()) {
            json items = json::array();
            for (const auto &[message, attachment] : attachments) {
                items.push_back(attachment_json(attachment, conversation, message, base_url));
            }
            metadata["attachments"] = items;
        }
        json out = {
            {"id", first->id},
            {"role", "assistant"},
            {"content", content},
            {"sessionId", conversation},
            {"branchId", group},
            {"metadata", metadata},
            {"createdAt", first->created},
        };
        if (!thinking.empty()) {
            out["thinking"] = thinking;
        }
        return out;
    }
};

}  // namespace

json reply_so_far(const std::vector<StoredMessage> &path, const std::string &user_message) {
    Reply reply;
    bool seen = false;
    for (const StoredMessage &stored : path) {
        if (stored.id == user_message) {
            seen = true;
        } else if (seen && stored.message.role != Role::User) {
            reply.add(stored);
        }
    }
    return {{"content", reply.content}, {"thinking", reply.thinking}, {"parts", reply.parts}};
}

HttpResponse ok_response(const json &data) {
    HttpResponse response;
    response.body = json{{"ok", true}, {"data", data}}.dump(-1, ' ', false, json::error_handler_t::replace);
    return response;
}

HttpResponse error_response(int status, const std::string &code, const std::string &message) {
    HttpResponse response;
    response.status = status;
    response.body = json{{"ok", false}, {"error", {{"code", code}, {"message", message}}}}.dump(
        -1, ' ', false, json::error_handler_t::replace);
    return response;
}

json body_json(const HttpRequest &request) {
    json parsed = json::parse(request.body, nullptr, false);
    return parsed.is_object() ? parsed : json::object();
}

std::string json_text(const json &value, const std::string &name) {
    if (!value.is_object() || !value.contains(name) || !value[name].is_string()) {
        return "";
    }
    return value[name].get<std::string>();
}

json route_json(const ModelRoute &route) {
    if (route.empty()) {
        return nullptr;
    }
    return {{"provider", route.provider}, {"model", route.model}};
}

ModelRoute route_from_json(const json &value) {
    return {json_text(value, "provider"), json_text(value, "model")};
}

Kten route_kten(const ModelRoute &route) {
    return Kten::object("Route").set("provider", route.provider).set("model", route.model);
}

ModelRoute route_from_kten(const std::optional<Kten> &value) {
    if (!value) {
        return {};
    }
    return {value->text_or("provider"), value->text_or("model")};
}

json project_json(const Project &project, const ModelRoute &route) {
    return {
        {"id", project.id},
        {"title", project.name},
        {"goal", project.instructions},
        {"description", nullptr},
        {"modelRoute", route_json(route)},
        {"createdAt", project.created},
        {"updatedAt", project.updated},
    };
}

json page_json(const WorkspacePage &page) {
    json blocks = json::parse(page.blocks, nullptr, false);
    return {
        {"id", page.id},
        {"workspaceId", page.project},
        {"parentPageId", page.parent.empty() ? json(nullptr) : json(page.parent)},
        {"userId", "local"},
        {"title", page.title},
        {"icon", page.icon.empty() ? json(nullptr) : json(page.icon)},
        {"section", page.section},
        {"blocks", blocks.is_array() ? blocks : json::array()},
        {"order", page.order},
        {"createdAt", page.created},
        {"updatedAt", page.updated},
    };
}

json conversation_json(const Conversation &conversation, bool generating) {
    ModelRoute route{conversation.provider, conversation.model};
    return {
        {"id", conversation.id},
        {"projectId", conversation.project},
        {"workspaceId", conversation.project},
        {"title", conversation.title},
        {"modelRoute", route_json(route)},
        {"thinkingVariant", conversation.reasoning.empty() ? json(nullptr) : json(conversation.reasoning)},
        {"activeBranchId", conversation.leaf.empty() ? json(nullptr) : json(conversation.leaf)},
        {"pinnedAt", optional_time(conversation.pinned_at)},
        {"archivedAt", optional_time(conversation.archived_at)},
        {"createdAt", conversation.created},
        {"updatedAt", conversation.updated},
        {"runStatus", generating ? "generating" : "idle"},
        {"lastReplyAt", optional_time(conversation.last_reply_at)},
        {"unread", conversation.last_reply_at > conversation.read_at},
    };
}

json attachment_json(const Attachment &attachment, const std::string &conversation,
                     const std::string &message, const std::string &base_url) {
    return {
        {"id", attachment.id},
        {"conversationId", conversation},
        {"messageId", message.empty() ? json(nullptr) : json(message)},
        {"kind", attachment_kind(attachment.mime)},
        {"filename", attachment.filename},
        {"mimeType", attachment.mime},
        {"size", attachment.size},
        {"url", base_url + "/api/files/" + attachment.id},
    };
}

json display_messages(const std::vector<StoredMessage> &path, const std::string &conversation,
                      const std::string &base_url) {
    json items = json::array();
    Reply reply;
    std::string group;
    auto flush = [&]() {
        if (reply.first) {
            items.push_back(reply.dto(conversation, group, base_url));
        }
        reply = Reply();
    };
    for (const StoredMessage &stored : path) {
        if (stored.message.role == Role::System) {
            continue;
        }
        if (stored.message.role != Role::User) {
            reply.add(stored);
            continue;
        }
        flush();
        group = stored.id;
        json attachments = json::array();
        for (const Attachment &attachment : stored.message.attachments) {
            attachments.push_back(attachment_json(attachment, conversation, stored.id, base_url));
        }
        items.push_back({
            {"id", stored.id},
            {"role", "user"},
            {"content", stored.message.content},
            {"sessionId", conversation},
            {"branchId", stored.id},
            {"metadata", {{"attachments", attachments}}},
            {"createdAt", stored.created},
        });
    }
    flush();
    return items;
}

json version_groups(const std::vector<StoredMessage> &messages) {
    std::map<std::string, std::vector<const StoredMessage *>> by_parent;
    std::vector<std::string> order;
    for (const StoredMessage &stored : messages) {
        if (stored.message.role != Role::User) {
            continue;
        }
        auto &siblings = by_parent[stored.parent];
        if (siblings.empty()) {
            order.push_back(stored.parent);
        }
        siblings.push_back(&stored);
    }
    json groups = json::array();
    for (const std::string &parent : order) {
        const auto &siblings = by_parent[parent];
        if (siblings.size() < 2) {
            continue;
        }
        json versions = json::array();
        for (const StoredMessage *version : siblings) {
            versions.push_back({{"messageId", version->id},
                                {"branchId", version->id},
                                {"createdAt", version->created}});
        }
        groups.push_back({{"rootMessageId", siblings.front()->id}, {"versions", versions}});
    }
    return groups;
}

std::string base_url_of(const std::string &host) {
    return "http://" + (host.empty() ? std::string("localhost:3000") : host);
}

}  // namespace harmony
