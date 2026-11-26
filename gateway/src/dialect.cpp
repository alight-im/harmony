#include "dialect.h"

#include <algorithm>
#include <vector>

namespace gateway {
namespace {

constexpr const char *codex_default_instructions = "You are a helpful assistant.";

bool codex_field(std::string_view key) {
    static constexpr std::string_view allowed[] = {
        "instructions", "input",  "tools", "tool_choice", "parallel_tool_calls", "reasoning",
        "include",      "prompt_cache_key", "text"};
    return std::find(std::begin(allowed), std::end(allowed), key) != std::end(allowed);
}

// Reasoning another provider signed, or reasoning with nothing to send back,
// cannot go to OpenAI; item ids point at stored items, which a stateless call
// has none of.
void write_input(Element input, std::string &out) {
    out += '[';
    if (is_string(input)) {
        out += R"({"type":"message","role":"user","content":[{"type":"input_text","text":)";
        append_string(out, std::string_view(input.get_string().value_unsafe()));
        out += "}]}]";
        return;
    }
    bool first = true;
    if (input.is_array()) {
        for (Element item : input.get_array()) {
            if (!item.is_object()) {
                continue;
            }
            if (text(item, "type") == "reasoning") {
                std::string_view secret = text(item, "encrypted_content");
                if (secret.empty() || secret.rfind("anthropic", 0) == 0) {
                    continue;
                }
            }
            out += first ? "{" : ",{";
            first = false;
            bool first_field = true;
            for (auto field : item.get_object()) {
                if (field.key == "id") {
                    continue;
                }
                out += first_field ? "" : ",";
                first_field = false;
                append_key(out, field.key);
                out += raw(field.value);
            }
            out += '}';
        }
    }
    out += ']';
}

std::string_view sniff_type(std::string_view data) {
    std::size_t at = data.find("\"type\":\"");
    if (at == std::string_view::npos || at > 64) {
        return {};
    }
    at += 8;
    std::size_t end = data.find('"', at);
    return end == std::string_view::npos ? std::string_view() : data.substr(at, end - at);
}

void read_usage(Element usage, Usage &out) {
    out.known = true;
    out.input = integer(usage, "input_tokens");
    out.output = integer(usage, "output_tokens");
    Element details;
    if (member(usage, "input_tokens_details", details)) {
        out.cached = integer(details, "cached_tokens");
    }
    if (member(usage, "output_tokens_details", details)) {
        out.reasoning = integer(details, "reasoning_tokens");
    }
}

class ResponsesDecoder : public Decoder {
public:
    ResponsesDecoder(std::string model, EventSink sink) : model_(std::move(model)), sink_(std::move(sink)) {}

    void event(std::string_view name, std::string_view data) override {
        if (ended_ || data.empty() || data == "[DONE]") {
            return;
        }
        std::string_view type = name.empty() ? sniff_type(data) : name;
        if (sink_) {
            sink_(type, data);
        }
        bool terminal = type == "response.completed" || type == "response.incomplete" ||
                        type == "response.failed";
        if (type == "response.output_item.done" && !sink_) {
            Element parsed;
            Element item;
            if (event_parser().parse(data).get(parsed) == simdjson::SUCCESS && member(parsed, "item", item)) {
                items_.push_back(raw(item));
            }
        } else if (type == "error") {
            Element parsed;
            if (event_parser().parse(data).get(parsed) == simdjson::SUCCESS) {
                Element error;
                Element source = member(parsed, "error", error) ? error : parsed;
                error_code_ = std::string(text(source, "code", "upstream_error"));
                error_message_ = std::string(text(source, "message", "The provider reported an error."));
            }
        } else if (terminal) {
            finish(type, data);
        }
    }

    void end() override {
        if (!ended_) {
            fail(error_code_.empty() ? "stream_ended" : error_code_,
                 error_message_.empty() ? "The provider closed the stream before the response ended."
                                        : error_message_);
        }
    }

    void fail(std::string_view code, std::string_view message) override {
        if (ended_) {
            return;
        }
        ended_ = true;
        failed_ = true;
        result_ = "{\"id\":\"" + random_id("resp") + "\",\"object\":\"response\",\"status\":\"failed\",\"model\":";
        append_string(result_, model_);
        result_ += ",\"output\":[],\"error\":{\"code\":";
        append_string(result_, code);
        result_ += ",\"message\":";
        append_string(result_, message);
        result_ += "}}";
        if (sink_) {
            sink_("response.failed", "{\"type\":\"response.failed\",\"response\":" + result_ + "}");
        }
    }

    bool ended() const override { return ended_; }
    bool failed() const override { return failed_; }
    const std::string &result() const override { return result_; }
    const Usage &usage() const override { return usage_; }

private:
    void finish(std::string_view type, std::string_view data) {
        ended_ = true;
        failed_ = type == "response.failed";
        Element parsed;
        Element response;
        if (event_parser().parse(data).get(parsed) != simdjson::SUCCESS ||
            !member(parsed, "response", response) || !response.is_object()) {
            return;
        }
        Element usage;
        if (member(response, "usage", usage) && usage.is_object()) {
            read_usage(usage, usage_);
        }
        if (sink_) {
            return;
        }
        result_ = "{";
        bool first = true;
        for (auto field : response.get_object()) {
            result_ += first ? "" : ",";
            first = false;
            append_key(result_, field.key);
            if (field.key == "output" && !items_.empty()) {
                result_ += '[';
                for (std::size_t index = 0; index < items_.size(); ++index) {
                    result_ += index ? "," : "";
                    result_ += items_[index];
                }
                result_ += ']';
            } else {
                result_ += raw(field.value);
            }
        }
        result_ += '}';
    }

    std::string model_;
    EventSink sink_;
    std::vector<std::string> items_;
    std::string error_code_;
    std::string error_message_;
    std::string result_;
    Usage usage_;
    bool ended_ = false;
    bool failed_ = false;
};

}  // namespace

simdjson::dom::parser &scratch_parser() {
    static thread_local simdjson::dom::parser parser;
    return parser;
}

simdjson::dom::parser &event_parser() {
    static thread_local simdjson::dom::parser parser;
    return parser;
}

std::string_view effort_of(Element request) {
    Element reasoning;
    if (!member(request, "reasoning", reasoning)) {
        return {};
    }
    return text(reasoning, "effort");
}

bool split_data_url(std::string_view url, std::string_view &mime, std::string_view &payload) {
    if (url.rfind("data:", 0) != 0) {
        return false;
    }
    std::size_t comma = url.find(',');
    if (comma == std::string_view::npos) {
        return false;
    }
    std::string_view head = url.substr(5, comma - 5);
    std::size_t semicolon = head.find(';');
    mime = head.substr(0, semicolon);
    payload = url.substr(comma + 1);
    return head.find(";base64") != std::string_view::npos;
}

std::string object_or_empty(std::string_view text) {
    Element parsed;
    if (scratch_parser().parse(text).get(parsed) == simdjson::SUCCESS && parsed.is_object()) {
        return raw(parsed);
    }
    return "{}";
}

std::string joined_text(Element content) {
    if (is_string(content)) {
        return std::string(content.get_string().value_unsafe());
    }
    std::string out;
    if (content.is_array()) {
        for (Element part : content.get_array()) {
            std::string_view value = text(part, "text");
            if (!value.empty()) {
                out += out.empty() ? "" : "\n";
                out += value;
            }
        }
    }
    return out;
}

const char *const custom_tool_parameters =
    R"({"type":"object","properties":{"input":{"type":"string","description":"The entire raw input for this tool, in the format its description gives."}},"required":["input"]})";

std::string custom_tool_description(Element tool) {
    std::string out(text(tool, "description"));
    Element format;
    if (member(tool, "format", format) && text(format, "type") == "grammar") {
        out += out.empty() ? "" : "\n\n";
        out += "Pass the whole input as the `input` string. It must match this ";
        out += text(format, "syntax", "lark");
        out += " grammar:\n";
        out += text(format, "definition");
    }
    return out;
}

std::string custom_call_arguments(Element item) {
    std::string out = "{\"input\":";
    append_string(out, text(item, "input"));
    return out + "}";
}

bool build_responses(Element request, const Call &call, Outbound &out, std::string &error) {
    const ProviderSpec &spec = call.spec;
    std::string body = "{\"model\":";
    append_string(body, call.model);
    body += ",\"stream\":true,\"store\":false";
    bool instructions = false;
    std::vector<std::string> include;
    for (auto field : request.get_object()) {
        std::string_view key = field.key;
        if (key == "model" || key == "stream" || key == "store" || key == "background") {
            continue;
        }
        if (spec.codex && !codex_field(key)) {
            continue;
        }
        if (key == "include") {
            if (field.value.is_array()) {
                for (Element entry : field.value.get_array()) {
                    if (is_string(entry)) {
                        include.emplace_back(entry.get_string().value_unsafe());
                    }
                }
            }
            continue;
        }
        if (key == "instructions") {
            if (!is_string(field.value) || field.value.get_string().value_unsafe().empty()) {
                continue;
            }
            instructions = true;
        }
        body += ',';
        append_key(body, key);
        if (key == "input") {
            write_input(field.value, body);
        } else {
            body += raw(field.value);
        }
    }
    if (spec.codex && !instructions) {
        body += ",\"instructions\":";
        append_string(body, codex_default_instructions);
    }
    Element reasoning;
    if (spec.codex || member(request, "reasoning", reasoning)) {
        include.emplace_back("reasoning.encrypted_content");
    }
    std::sort(include.begin(), include.end());
    include.erase(std::unique(include.begin(), include.end()), include.end());
    if (!include.empty()) {
        body += ",\"include\":[";
        for (std::size_t index = 0; index < include.size(); ++index) {
            body += index ? "," : "";
            append_string(body, include[index]);
        }
        body += ']';
    }
    body += '}';

    if (spec.codex && call.key.account_id().empty()) {
        error = "the ChatGPT key has no account id";
        return false;
    }
    out.url = spec.base_url + "/responses";
    out.body = std::move(body);
    out.headers = {"Authorization: Bearer " + call.key.secret(), "Content-Type: application/json",
                   "Accept: text/event-stream"};
    if (spec.codex) {
        out.headers.push_back("chatgpt-account-id: " + call.key.account_id());
        out.headers.push_back("originator: codex_cli_rs");
        out.headers.push_back(std::string("version: ") + codex_client_version);
        out.headers.push_back("OpenAI-Beta: responses=experimental");
        if (std::string_view session = text(request, "prompt_cache_key"); !session.empty()) {
            out.headers.push_back("session_id: " + std::string(session));
        }
    }
    for (const auto &[name, value] : spec.headers) {
        out.headers.push_back(name + ": " + value);
    }
    return true;
}

std::unique_ptr<Decoder> responses_decoder(std::string model, EventSink sink) {
    return std::make_unique<ResponsesDecoder>(std::move(model), std::move(sink));
}

}  // namespace gateway
