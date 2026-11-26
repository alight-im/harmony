#include "store_codec.h"

namespace harmony {
namespace {

const char *role_name(Role role) {
    switch (role) {
    case Role::System:
        return "System";
    case Role::User:
        return "User";
    case Role::Assistant:
        return "Assistant";
    case Role::Tool:
        return "Tool";
    }
    return "User";
}

Role role_from(const Kten *value) {
    std::string name = value && value->is(Kten::Kind::Case) ? value->tag() : "";
    if (name == "System") {
        return Role::System;
    }
    if (name == "Assistant") {
        return Role::Assistant;
    }
    if (name == "Tool") {
        return Role::Tool;
    }
    return Role::User;
}

const char *status_name(MessageStatus status) {
    switch (status) {
    case MessageStatus::Complete:
        return "Complete";
    case MessageStatus::Streaming:
        return "Streaming";
    case MessageStatus::Stopped:
        return "Stopped";
    case MessageStatus::Failed:
        return "Failed";
    }
    return "Complete";
}

MessageStatus status_from(const Kten *value) {
    std::string name = value && value->is(Kten::Kind::Case) ? value->tag() : "";
    if (name == "Streaming") {
        return MessageStatus::Streaming;
    }
    if (name == "Stopped") {
        return MessageStatus::Stopped;
    }
    if (name == "Failed") {
        return MessageStatus::Failed;
    }
    return MessageStatus::Complete;
}

Kten encode_output(const Output &output) {
    switch (output.kind) {
    case Output::Kind::Text: {
        Kten value = Kten::object("Text");
        value.set("text", output.text);
        if (!output.phase.empty()) {
            value.set("phase", output.phase);
        }
        return value;
    }
    case Output::Kind::Reason: {
        Kten value = Kten::object("Reason");
        value.set("text", output.text)
            .set("signature", output.signature)
            .set("full_reasoning", output.full_reasoning);
        if (!output.origin.empty()) {
            value.set("origin", output.origin);
        }
        return value;
    }
    case Output::Kind::Call:
        return Kten::object("Call")
            .set("id", output.call.id)
            .set("name", output.call.name)
            .set("input", output.call.input);
    }
    return Kten::object("Text");
}

Output decode_output(const Kten &value) {
    Output output;
    if (value.tag() == "Call") {
        output.kind = Output::Kind::Call;
        output.call.id = value.text_or("id");
        output.call.name = value.text_or("name");
        output.call.input = value.text_or("input");
        return output;
    }
    output.kind = value.tag() == "Reason" ? Output::Kind::Reason : Output::Kind::Text;
    output.text = value.text_or("text");
    output.signature = value.text_or("signature");
    output.origin = value.text_or("origin");
    output.full_reasoning = value.bool_or("full_reasoning");
    output.phase = value.text_or("phase");
    return output;
}

Kten encode_result(const ToolResult &result) {
    return Kten::object("Result")
        .set("call_id", result.call_id)
        .set("name", result.name)
        .set("output", result.output)
        .set("error", result.error)
        .set("failed", result.failed);
}

ToolResult decode_result(const Kten &value) {
    ToolResult result;
    result.call_id = value.text_or("call_id");
    result.name = value.text_or("name");
    result.output = value.text_or("output");
    result.error = value.text_or("error");
    result.failed = value.bool_or("failed");
    return result;
}

}  // namespace

Kten encode_project(const Project &project) {
    return Kten::object("Project")
        .set("id", project.id)
        .set("name", project.name)
        .set("instructions", project.instructions)
        .set("created", project.created)
        .set("updated", project.updated)
        .set("archived", project.archived);
}

Project decode_project(const Kten &record) {
    Project project;
    project.id = record.text_or("id");
    project.name = record.text_or("name");
    project.instructions = record.text_or("instructions");
    project.created = record.int_or("created");
    project.updated = record.int_or("updated");
    project.archived = record.bool_or("archived");
    return project;
}

Kten encode_page(const WorkspacePage &page) {
    return Kten::object("Page")
        .set("id", page.id)
        .set("project", page.project)
        .set("parent", page.parent)
        .set("title", page.title)
        .set("icon", page.icon)
        .set("section", page.section)
        .set("blocks", page.blocks)
        .set("order", Kten::floating(page.order))
        .set("created", page.created)
        .set("updated", page.updated);
}

WorkspacePage decode_page(const Kten &record) {
    WorkspacePage page;
    page.id = record.text_or("id");
    page.project = record.text_or("project");
    page.parent = record.text_or("parent");
    page.title = record.text_or("title");
    page.icon = record.text_or("icon");
    page.section = record.text_or("section");
    page.blocks = record.text_or("blocks", "[]");
    const Kten *order = record.get("order");
    page.order = order && order->is(Kten::Kind::Float) ? order->as_float() : 0;
    page.created = record.int_or("created");
    page.updated = record.int_or("updated");
    return page;
}

Kten encode_conversation(const Conversation &conversation) {
    return Kten::object("Conversation")
        .set("id", conversation.id)
        .set("project", conversation.project)
        .set("title", conversation.title)
        .set("provider", conversation.provider)
        .set("model", conversation.model)
        .set("reasoning", conversation.reasoning)
        .set("leaf", conversation.leaf)
        .set("created", conversation.created)
        .set("updated", conversation.updated)
        .set("read_at", conversation.read_at)
        .set("last_reply_at", conversation.last_reply_at)
        .set("pinned_at", conversation.pinned_at)
        .set("archived_at", conversation.archived_at);
}

Conversation decode_conversation(const Kten &record) {
    Conversation conversation;
    conversation.id = record.text_or("id");
    conversation.project = record.text_or("project");
    conversation.title = record.text_or("title");
    conversation.provider = record.text_or("provider");
    conversation.model = record.text_or("model");
    conversation.reasoning = record.text_or("reasoning");
    conversation.leaf = record.text_or("leaf");
    conversation.created = record.int_or("created");
    conversation.updated = record.int_or("updated");
    conversation.read_at = record.int_or("read_at");
    conversation.last_reply_at = record.int_or("last_reply_at");
    conversation.pinned_at = record.int_or("pinned_at");
    conversation.archived_at = record.int_or("archived_at");
    return conversation;
}

Kten encode_stored_message(const StoredMessage &stored) {
    Kten outputs = Kten::list();
    for (const Output &output : stored.message.outputs) {
        outputs.push(encode_output(output));
    }
    Kten results = Kten::list();
    for (const ToolResult &result : stored.message.results) {
        results.push(encode_result(result));
    }
    Kten attachments = Kten::list();
    for (const Attachment &attachment : stored.message.attachments) {
        attachments.push(Kten::object("Attachment")
                             .set("id", attachment.id)
                             .set("filename", attachment.filename)
                             .set("mime", attachment.mime)
                             .set("size", static_cast<std::int64_t>(attachment.size)));
    }
    return Kten::object("Message")
        .set("id", stored.id)
        .set("parent", stored.parent)
        .set("model", stored.model)
        .set("created", stored.created)
        .set("status", Kten::variant(status_name(stored.status)))
        .set("role", Kten::variant(role_name(stored.message.role)))
        .set("content", stored.message.content)
        .set("outputs", std::move(outputs))
        .set("results", std::move(results))
        .set("attachments", std::move(attachments));
}

StoredMessage decode_stored_message(const Kten &record) {
    StoredMessage stored;
    stored.id = record.text_or("id");
    stored.parent = record.text_or("parent");
    stored.model = record.text_or("model");
    stored.created = record.int_or("created");
    stored.status = status_from(record.get("status"));
    stored.message.role = role_from(record.get("role"));
    stored.message.content = record.text_or("content");
    if (const Kten *outputs = record.get("outputs")) {
        for (const Kten &output : outputs->items()) {
            stored.message.outputs.push_back(decode_output(output));
        }
    }
    if (const Kten *results = record.get("results")) {
        for (const Kten &result : results->items()) {
            stored.message.results.push_back(decode_result(result));
        }
    }
    if (const Kten *attachments = record.get("attachments")) {
        for (const Kten &item : attachments->items()) {
            Attachment attachment;
            attachment.id = item.text_or("id");
            attachment.filename = item.text_or("filename");
            attachment.mime = item.text_or("mime");
            attachment.size = item.int_or("size");
            stored.message.attachments.push_back(std::move(attachment));
        }
    }
    return stored;
}

Kten encode_memory(const MemoryEntry &entry) {
    return Kten::object("Memory")
        .set("id", entry.id)
        .set("text", entry.text)
        .set("reason", entry.reason)
        .set("source", entry.source)
        .set("durability", entry.durability)
        .set("created", entry.created);
}

MemoryEntry decode_memory(const Kten &record) {
    MemoryEntry entry;
    entry.id = record.text_or("id");
    entry.text = record.text_or("text");
    entry.reason = record.text_or("reason");
    entry.source = record.text_or("source");
    entry.durability = record.text_or("durability");
    entry.created = record.int_or("created");
    return entry;
}

Kten encode_memory_page(const MemoryPage &page) {
    return Kten::object("MemoryPage")
        .set("id", page.id)
        .set("title", page.title)
        .set("summary", page.summary)
        .set("content", page.content)
        .set("created", page.created)
        .set("updated", page.updated);
}

MemoryPage decode_memory_page(const Kten &record) {
    MemoryPage page;
    page.id = record.text_or("id");
    page.title = record.text_or("title");
    page.summary = record.text_or("summary");
    page.content = record.text_or("content");
    page.created = record.int_or("created");
    page.updated = record.int_or("updated");
    return page;
}

Kten encode_deleted(const std::string &tag, const std::string &id) {
    return Kten::object(tag + "Deleted").set("id", id);
}

}  // namespace harmony
