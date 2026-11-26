#include "response_builder.h"

#include <chrono>
#include <random>

#include "json.h"

namespace gateway {

void Usage::write(std::string &out) const {
    out += "{\"input_tokens\":" + std::to_string(input);
    out += ",\"input_tokens_details\":{\"cached_tokens\":" + std::to_string(cached);
    out += "},\"output_tokens\":" + std::to_string(output);
    out += ",\"output_tokens_details\":{\"reasoning_tokens\":" + std::to_string(reasoning);
    out += "},\"total_tokens\":" + std::to_string(input + output) + "}";
}

std::string random_id(std::string_view prefix) {
    static thread_local std::mt19937_64 engine{std::random_device{}()};
    static const char digits[] = "0123456789abcdef";
    std::string id(prefix);
    id += '_';
    for (int round = 0; round < 2; ++round) {
        std::uint64_t value = engine();
        for (int nibble = 0; nibble < 16; ++nibble) {
            id += digits[(value >> (nibble * 4)) & 15];
        }
    }
    return id;
}

ResponseBuilder::ResponseBuilder(std::string model, EventSink sink)
    : model_(std::move(model)), sink_(std::move(sink)), id_(random_id("resp")) {
    using namespace std::chrono;
    created_ = duration_cast<seconds>(system_clock::now().time_since_epoch()).count();
}

void ResponseBuilder::emit(std::string_view name, std::string &payload) {
    if (!sink_) {
        return;
    }
    std::string data = "{\"type\":\"";
    data += name;
    data += "\",\"sequence_number\":" + std::to_string(sequence_++);
    if (!payload.empty()) {
        data += ',';
        data += payload;
    }
    data += '}';
    sink_(name, data);
}

std::string ResponseBuilder::envelope(std::string_view status, std::string_view extra) const {
    std::string out = "{\"id\":\"" + id_ + "\",\"object\":\"response\",\"created_at\":" +
                      std::to_string(created_) + ",\"status\":\"";
    out += status;
    out += "\",\"model\":";
    append_string(out, model_);
    out += ",\"output\":[";
    if (status != "in_progress") {
        for (std::size_t index = 0; index < items_.size(); ++index) {
            out += index ? "," : "";
            out += items_[index];
        }
    }
    out += ']';
    out += extra;
    out += '}';
    return out;
}

void ResponseBuilder::start() {
    if (started_) {
        return;
    }
    started_ = true;
    if (!sink_) {
        return;
    }
    std::string payload = "\"response\":" + envelope("in_progress", "");
    emit("response.created", payload);
    payload = "\"response\":" + envelope("in_progress", "");
    emit("response.in_progress", payload);
}

void ResponseBuilder::open(Open kind) {
    if (open_ == kind) {
        return;
    }
    close_item();
    start();
    open_ = kind;
    buffer_.clear();
    secret_.clear();
    std::string index = std::to_string(items_.size());
    std::string payload = "\"output_index\":" + index + ",\"item\":";
    if (kind == Open::Reasoning) {
        item_id_ = random_id("rs");
        payload += "{\"id\":\"" + item_id_ + "\",\"type\":\"reasoning\",\"summary\":[]}";
        emit("response.output_item.added", payload);
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index +
                  ",\"summary_index\":0,\"part\":{\"type\":\"summary_text\",\"text\":\"\"}";
        emit("response.reasoning_summary_part.added", payload);
    } else if (kind == Open::Message) {
        item_id_ = random_id("msg");
        payload += "{\"id\":\"" + item_id_ +
                   "\",\"type\":\"message\",\"status\":\"in_progress\",\"role\":\"assistant\",\"content\":[]}";
        emit("response.output_item.added", payload);
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index +
                  ",\"content_index\":0,\"part\":{\"type\":\"output_text\",\"text\":\"\",\"annotations\":[]}";
        emit("response.content_part.added", payload);
    } else if (kind == Open::Call) {
        item_id_ = random_id("fc");
        payload += "{\"id\":\"" + item_id_ + "\",\"type\":\"function_call\",\"status\":\"in_progress\",\"call_id\":";
        append_string(payload, call_id_);
        payload += ",\"name\":";
        append_string(payload, call_name_);
        payload += ",\"arguments\":\"\"}";
        emit("response.output_item.added", payload);
    }
}

void ResponseBuilder::reasoning(std::string_view text) {
    open(Open::Reasoning);
    buffer_.append(text);
    if (sink_ && !text.empty()) {
        std::string payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" +
                              std::to_string(items_.size()) + ",\"summary_index\":0,\"delta\":";
        append_string(payload, text);
        emit("response.reasoning_summary_text.delta", payload);
    }
}

void ResponseBuilder::reasoning_secret(std::string_view encrypted) {
    open(Open::Reasoning);
    secret_.append(encrypted);
}

void ResponseBuilder::text(std::string_view text) {
    open(Open::Message);
    buffer_.append(text);
    if (sink_ && !text.empty()) {
        std::string payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" +
                              std::to_string(items_.size()) + ",\"content_index\":0,\"delta\":";
        append_string(payload, text);
        payload += ",\"logprobs\":[]";
        emit("response.output_text.delta", payload);
    }
}

void ResponseBuilder::call(std::string_view call_id, std::string_view name) {
    close_item();
    call_id_.assign(call_id.empty() ? std::string_view(random_id("call")) : call_id);
    call_name_.assign(name);
    open(Open::Call);
}

void ResponseBuilder::call_arguments(std::string_view text) {
    if (open_ != Open::Call) {
        return;
    }
    buffer_.append(text);
    if (sink_ && !text.empty()) {
        std::string payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" +
                              std::to_string(items_.size()) + ",\"delta\":";
        append_string(payload, text);
        emit("response.function_call_arguments.delta", payload);
    }
}

void ResponseBuilder::close_item() {
    if (open_ == Open::None) {
        return;
    }
    std::string index = std::to_string(items_.size());
    std::string item;
    std::string payload;
    if (open_ == Open::Reasoning) {
        if (!buffer_.empty() || secret_.empty()) {
            payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index + ",\"summary_index\":0,\"text\":";
            append_string(payload, buffer_);
            emit("response.reasoning_summary_text.done", payload);
        }
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index +
                  ",\"summary_index\":0,\"part\":{\"type\":\"summary_text\",\"text\":";
        append_string(payload, buffer_);
        payload += '}';
        emit("response.reasoning_summary_part.done", payload);
        item = "{\"id\":\"" + item_id_ + "\",\"type\":\"reasoning\",\"summary\":[";
        if (!buffer_.empty()) {
            item += "{\"type\":\"summary_text\",\"text\":";
            append_string(item, buffer_);
            item += '}';
        }
        item += ']';
        if (!secret_.empty()) {
            item += ",\"encrypted_content\":";
            append_string(item, secret_);
        }
        item += '}';
    } else if (open_ == Open::Message) {
        std::string part = "{\"type\":\"output_text\",\"text\":";
        append_string(part, buffer_);
        part += ",\"annotations\":[]}";
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index + ",\"content_index\":0,\"text\":";
        append_string(payload, buffer_);
        payload += ",\"logprobs\":[]";
        emit("response.output_text.done", payload);
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index +
                  ",\"content_index\":0,\"part\":" + part;
        emit("response.content_part.done", payload);
        item = "{\"id\":\"" + item_id_ +
               "\",\"type\":\"message\",\"status\":\"completed\",\"role\":\"assistant\",\"content\":[" + part + "]}";
    } else {
        if (buffer_.empty()) {
            buffer_ = "{}";
        }
        payload = "\"item_id\":\"" + item_id_ + "\",\"output_index\":" + index + ",\"arguments\":";
        append_string(payload, buffer_);
        emit("response.function_call_arguments.done", payload);
        item = "{\"id\":\"" + item_id_ + "\",\"type\":\"function_call\",\"status\":\"completed\",\"call_id\":";
        append_string(item, call_id_);
        item += ",\"name\":";
        append_string(item, call_name_);
        item += ",\"arguments\":";
        append_string(item, buffer_);
        item += '}';
    }
    payload = "\"output_index\":" + index + ",\"item\":" + item;
    emit("response.output_item.done", payload);
    items_.push_back(std::move(item));
    open_ = Open::None;
    buffer_.clear();
    secret_.clear();
}

void ResponseBuilder::finish(std::string_view incomplete_reason) {
    if (ended_) {
        return;
    }
    start();
    close_item();
    ended_ = true;
    std::string extra = ",\"usage\":";
    usage_.write(extra);
    if (!incomplete_reason.empty()) {
        extra += ",\"incomplete_details\":{\"reason\":";
        append_string(extra, incomplete_reason);
        extra += '}';
    }
    result_ = envelope(incomplete_reason.empty() ? "completed" : "incomplete", extra);
    std::string payload = "\"response\":" + result_;
    emit(incomplete_reason.empty() ? "response.completed" : "response.incomplete", payload);
}

void ResponseBuilder::fail(std::string_view code, std::string_view message) {
    if (ended_) {
        return;
    }
    start();
    close_item();
    ended_ = true;
    std::string extra = ",\"error\":{\"code\":";
    append_string(extra, code);
    extra += ",\"message\":";
    append_string(extra, message);
    extra += '}';
    if (usage_.known) {
        extra += ",\"usage\":";
        usage_.write(extra);
    }
    result_ = envelope("failed", extra);
    std::string payload = "\"response\":" + result_;
    emit("response.failed", payload);
}

}  // namespace gateway
