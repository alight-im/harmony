// OpenAI-style chat completions, for providers with nothing newer. Reasoning
// they stream is shown but cannot be sent back, so it is dropped from input.
#include <unordered_set>
#include <vector>

#include "dialect.h"

namespace gateway {
namespace {

struct ChatMessage {
    std::string role;
    std::string content;  // JSON value, empty for null
    std::vector<std::string> calls;
    std::string call_id;
};

std::string user_content(Element content) {
    if (is_string(content)) {
        std::string out;
        append_string(out, content.get_string().value_unsafe());
        return out;
    }
    if (!content.is_array()) {
        return "\"\"";
    }
    std::vector<std::string> parts;
    bool media = false;
    for (Element part : content.get_array()) {
        std::string_view type = text(part, "type");
        std::string entry;
        if (type == "input_image") {
            std::string_view url = text(part, "image_url");
            if (url.empty()) {
                continue;
            }
            entry = R"({"type":"image_url","image_url":{"url":)";
            append_string(entry, url);
            entry += "}}";
            media = true;
        } else if (type == "input_file") {
            std::string_view data = text(part, "file_data");
            if (data.empty()) {
                continue;
            }
            entry = R"({"type":"file","file":{"filename":)";
            append_string(entry, text(part, "filename", "file"));
            entry += ",\"file_data\":";
            append_string(entry, data);
            entry += "}}";
            media = true;
        } else {
            std::string_view value = type == "refusal" ? text(part, "refusal") : text(part, "text");
            entry = R"({"type":"text","text":)";
            append_string(entry, value);
            entry += '}';
        }
        parts.push_back(std::move(entry));
    }
    std::string out;
    if (!media) {
        append_string(out, joined_text(content));
        return out;
    }
    out = "[";
    for (std::size_t index = 0; index < parts.size(); ++index) {
        out += index ? "," : "";
        out += parts[index];
    }
    return out + "]";
}

void write_tools(Element request, std::string &body) {
    Element tools;
    if (!member(request, "tools", tools) || !tools.is_array()) {
        return;
    }
    std::string list;
    for (Element tool : tools.get_array()) {
        bool custom = text(tool, "type") == "custom";
        if (text(tool, "type") != "function" && !custom) {
            continue;
        }
        list += list.empty() ? R"({"type":"function","function":{"name":)" : R"(,{"type":"function","function":{"name":)";
        append_string(list, text(tool, "name"));
        std::string description = custom ? custom_tool_description(tool) : std::string(text(tool, "description"));
        if (!description.empty()) {
            list += ",\"description\":";
            append_string(list, description);
        }
        Element schema;
        list += ",\"parameters\":";
        list += custom                                                    ? custom_tool_parameters
                : member(tool, "parameters", schema) && schema.is_object() ? raw(schema)
                                                                           : R"({"type":"object","properties":{}})";
        list += "}}";
    }
    if (list.empty()) {
        return;
    }
    body += ",\"tools\":[" + list + "]";
    Element choice;
    if (member(request, "tool_choice", choice)) {
        if (is_string(choice)) {
            body += ",\"tool_choice\":" + raw(choice);
        } else if (text(choice, "type") == "function") {
            body += R"(,"tool_choice":{"type":"function","function":{"name":)";
            append_string(body, text(choice, "name"));
            body += "}}";
        }
    }
    if (member(request, "parallel_tool_calls", choice) && choice.is_bool()) {
        body += ",\"parallel_tool_calls\":" + raw(choice);
    }
}

}  // namespace

bool build_chat(Element request, const Call &call, Outbound &out, std::string &error) {
    std::vector<ChatMessage> messages;
    std::string system(text(request, "instructions"));
    Element input;
    if (!member(request, "input", input)) {
        error = "input is required";
        return false;
    }
    if (is_string(input)) {
        messages.push_back(ChatMessage{"user", user_content(input), {}, {}});
    } else if (input.is_array()) {
        std::unordered_set<std::string> calls;
        for (Element item : input.get_array()) {
            if (text(item, "type") == "function_call" || text(item, "type") == "custom_tool_call") {
                calls.emplace(text(item, "call_id"));
            }
        }
        for (Element item : input.get_array()) {
            std::string_view type = text(item, "type", "message");
            if (type == "message") {
                std::string_view role = text(item, "role", "user");
                Element content;
                bool has_content = member(item, "content", content);
                if (role == "system" || role == "developer") {
                    if (has_content) {
                        system += system.empty() ? "" : "\n\n";
                        system += joined_text(content);
                    }
                } else if (role == "assistant") {
                    std::string value;
                    append_string(value, has_content ? joined_text(content) : "");
                    messages.push_back(ChatMessage{"assistant", value, {}, {}});
                } else {
                    messages.push_back(ChatMessage{"user", has_content ? user_content(content) : "\"\"", {}, {}});
                }
            } else if (type == "function_call" || type == "custom_tool_call") {
                if (messages.empty() || messages.back().role != "assistant") {
                    messages.push_back(ChatMessage{"assistant", "", {}, {}});
                }
                std::string entry = R"({"id":)";
                append_string(entry, text(item, "call_id"));
                entry += R"(,"type":"function","function":{"name":)";
                append_string(entry, text(item, "name"));
                entry += ",\"arguments\":";
                append_string(entry, type == "custom_tool_call" ? custom_call_arguments(item)
                                                                : object_or_empty(text(item, "arguments")));
                entry += "}}";
                messages.back().calls.push_back(std::move(entry));
            } else if ((type == "function_call_output" || type == "custom_tool_call_output") &&
                       calls.count(std::string(text(item, "call_id")))) {
                Element output;
                std::string value;
                append_string(value, member(item, "output", output) ? joined_text(output) : "");
                messages.push_back(ChatMessage{"tool", value, {}, std::string(text(item, "call_id"))});
            }
        }
    }

    std::string body = "{\"model\":";
    append_string(body, call.model);
    body += R"(,"stream":true,"stream_options":{"include_usage":true},"messages":[)";
    bool first = true;
    if (!system.empty()) {
        body += R"({"role":"system","content":)";
        append_string(body, system);
        body += '}';
        first = false;
    }
    for (const ChatMessage &message : messages) {
        body += first ? "{\"role\":\"" : ",{\"role\":\"";
        first = false;
        body += message.role + "\",\"content\":";
        body += message.content.empty() ? "null" : message.content;
        if (!message.calls.empty()) {
            body += ",\"tool_calls\":[";
            for (std::size_t index = 0; index < message.calls.size(); ++index) {
                body += index ? "," : "";
                body += message.calls[index];
            }
            body += ']';
        }
        if (!message.call_id.empty()) {
            body += ",\"tool_call_id\":";
            append_string(body, message.call_id);
        }
        body += '}';
    }
    body += ']';
    write_tools(request, body);

    Element value;
    if (std::int64_t limit = integer(request, "max_output_tokens", 0); limit > 0) {
        body += ",\"max_tokens\":" + std::to_string(limit);
    }
    for (const char *name : {"temperature", "top_p"}) {
        if (member(request, name, value) && value.is_number()) {
            body += ",\"";
            body += name;
            body += "\":" + raw(value);
        }
    }
    std::string_view effort = effort_of(request);
    if (!effort.empty() && call.spec.reasoning_param == "nested") {
        body += R"(,"reasoning":{"effort":)";
        append_string(body, effort);
        body += '}';
    } else if (!effort.empty() && call.spec.reasoning_param == "top") {
        body += ",\"reasoning_effort\":";
        append_string(body, effort);
    }
    Element options;
    Element format;
    if (member(request, "text", options) && member(options, "format", format)) {
        std::string_view type = text(format, "type");
        Element schema;
        if (type == "json_schema" && member(format, "schema", schema)) {
            body += R"(,"response_format":{"type":"json_schema","json_schema":{"name":)";
            append_string(body, text(format, "name", "output"));
            body += ",\"schema\":" + raw(schema);
            body += boolean(format, "strict") ? ",\"strict\":true}}" : "}}";
        } else if (type == "json_object") {
            body += R"(,"response_format":{"type":"json_object"})";
        }
    }
    body += '}';

    out.url = call.spec.base_url + "/chat/completions";
    out.body = std::move(body);
    out.headers = {"Authorization: Bearer " + call.key.secret(), "Content-Type: application/json",
                   "Accept: text/event-stream"};
    for (const auto &[name, header] : call.spec.headers) {
        out.headers.push_back(name + ": " + header);
    }
    return true;
}

namespace {

class ChatDecoder : public BuiltDecoder {
public:
    using BuiltDecoder::BuiltDecoder;

    void event(std::string_view, std::string_view data) override {
        if (builder_.ended()) {
            return;
        }
        if (data == "[DONE]") {
            finish();
            return;
        }
        Element chunk;
        if (event_parser().parse(data).get(chunk) != simdjson::SUCCESS || !chunk.is_object()) {
            return;
        }
        Element error;
        if (member(chunk, "error", error)) {
            fail(is_string(error) ? "upstream_error" : text(error, "code", "upstream_error"),
                 is_string(error) ? std::string_view(error.get_string().value_unsafe())
                                  : text(error, "message", "The provider reported an error."));
            return;
        }
        builder_.start();
        Element usage;
        if (member(chunk, "usage", usage) && usage.is_object()) {
            read_usage(usage);
        }
        Element choices;
        if (!member(chunk, "choices", choices) || !choices.is_array()) {
            return;
        }
        for (Element choice : choices.get_array()) {
            Element delta;
            if (member(choice, "delta", delta)) {
                read_delta(delta);
            }
            if (std::string_view reason = text(choice, "finish_reason"); !reason.empty()) {
                finish_reason_ = std::string(reason);
            }
        }
    }

    void end() override {
        if (builder_.ended()) {
            return;
        }
        if (finish_reason_.empty()) {
            fail("stream_ended", "The provider closed the stream before the response ended.");
        } else {
            finish();
        }
    }

private:
    void read_delta(Element delta) {
        std::string_view thought = text(delta, "reasoning_content");
        if (thought.empty()) {
            thought = text(delta, "reasoning");
        }
        if (!thought.empty()) {
            builder_.reasoning(thought);
        }
        if (std::string_view content = text(delta, "content"); !content.empty()) {
            builder_.text(content);
        }
        Element calls;
        if (!member(delta, "tool_calls", calls) || !calls.is_array()) {
            return;
        }
        for (Element entry : calls.get_array()) {
            std::int64_t index = integer(entry, "index", call_index_ < 0 ? 0 : call_index_);
            std::string_view id = text(entry, "id");
            Element function;
            bool has_function = member(entry, "function", function);
            if (index != call_index_ || (!id.empty() && id != call_id_)) {
                call_index_ = index;
                call_id_ = std::string(id);
                builder_.call(id, has_function ? text(function, "name") : std::string_view());
            }
            if (has_function) {
                builder_.call_arguments(text(function, "arguments"));
            }
        }
    }

    void read_usage(Element counts) {
        Usage &usage = builder_.usage();
        usage.known = true;
        usage.input = integer(counts, "prompt_tokens");
        usage.output = integer(counts, "completion_tokens");
        Element details;
        if (member(counts, "prompt_tokens_details", details)) {
            usage.cached = integer(details, "cached_tokens");
        }
        if (member(counts, "completion_tokens_details", details)) {
            usage.reasoning = integer(details, "reasoning_tokens");
        }
    }

    void finish() {
        if (finish_reason_ == "length") {
            builder_.finish("max_output_tokens");
        } else if (finish_reason_ == "content_filter") {
            builder_.finish("content_filter");
        } else {
            builder_.finish();
        }
    }

    std::string finish_reason_;
    std::int64_t call_index_ = -1;
    std::string call_id_;
};

}  // namespace

std::unique_ptr<Decoder> chat_decoder(std::string model, EventSink sink) {
    return std::make_unique<ChatDecoder>(std::move(model), std::move(sink));
}

}  // namespace gateway
