// The Anthropic Messages API. Reasoning comes back from Claude signed, and the
// signature has to return with it, so it rides in `encrypted_content` as
// "anthropic:<signature>" (or "anthropic-redacted:<data>" for redacted thinking).
#include <algorithm>
#include <unordered_set>
#include <vector>

#include "dialect.h"

namespace gateway {
namespace {

constexpr const char *claude_code_identity = "You are Claude Code, Anthropic's official CLI for Claude.";
constexpr std::string_view signed_prefix = "anthropic:";
constexpr std::string_view redacted_prefix = "anthropic-redacted:";
constexpr std::int64_t default_max_output = 32000;

struct Message {
    std::string role;
    std::vector<std::string> blocks;
    std::vector<std::string> uses;
    std::vector<std::string> results;
};

class Transcript {
public:
    void add(std::string_view role, std::string block) {
        if (messages.empty() || messages.back().role != role) {
            messages.push_back(Message{std::string(role), {}, {}, {}});
        }
        messages.back().blocks.push_back(std::move(block));
    }

    void use(std::string id, std::string block) {
        add("assistant", std::move(block));
        messages.back().uses.push_back(std::move(id));
    }

    void result(std::string id, std::string block) {
        add("user", std::move(block));
        messages.back().results.push_back(std::move(id));
    }

    // Every tool use needs a result in the next message, or Claude refuses the
    // whole conversation; an interrupted turn leaves some without one.
    void close_open_uses() {
        for (std::size_t index = 0; index < messages.size(); ++index) {
            if (messages[index].role != "assistant" || messages[index].uses.empty()) {
                continue;
            }
            if (index + 1 == messages.size() || messages[index + 1].role != "user") {
                messages.insert(messages.begin() + static_cast<long>(index) + 1, Message{"user", {}, {}, {}});
            }
            Message &next = messages[index + 1];
            std::vector<std::string> missing;
            for (const std::string &id : messages[index].uses) {
                if (std::find(next.results.begin(), next.results.end(), id) == next.results.end()) {
                    missing.push_back(id);
                }
            }
            for (auto it = missing.rbegin(); it != missing.rend(); ++it) {
                std::string block = R"({"type":"tool_result","tool_use_id":)";
                append_string(block, *it);
                block += R"(,"content":"The tool did not return a result.","is_error":true})";
                next.blocks.insert(next.blocks.begin(), std::move(block));
                next.results.push_back(*it);
            }
        }
    }

    std::vector<Message> messages;
};

std::string text_block(std::string_view value) {
    std::string block = R"({"type":"text","text":)";
    append_string(block, value);
    block += '}';
    return block;
}

// An image or PDF part as a Claude block, or empty when it has no usable source.
std::string media_block(Element part) {
    std::string_view type = text(part, "type");
    std::string_view url = type == "input_image" ? text(part, "image_url") : text(part, "file_data");
    Element nested;
    if (url.empty() && member(part, "image_url", nested)) {
        url = text(nested, "url");
    }
    std::string_view mime;
    std::string_view payload;
    std::string block;
    bool document = type == "input_file";
    if (split_data_url(url, mime, payload)) {
        if (document && mime != "application/pdf") {
            return "";
        }
        block = document ? R"({"type":"document","source":{"type":"base64","media_type":)"
                         : R"({"type":"image","source":{"type":"base64","media_type":)";
        append_string(block, mime);
        block += ",\"data\":";
        append_string(block, payload);
        block += "}}";
    } else if (url.rfind("http", 0) == 0) {
        block = document ? R"({"type":"document","source":{"type":"url","url":)"
                         : R"({"type":"image","source":{"type":"url","url":)";
        append_string(block, url);
        block += "}}";
    }
    return block;
}

void content_blocks(Element content, std::vector<std::string> &out) {
    if (is_string(content)) {
        std::string_view value = content.get_string().value_unsafe();
        if (!value.empty()) {
            out.push_back(text_block(value));
        }
        return;
    }
    if (!content.is_array()) {
        return;
    }
    for (Element part : content.get_array()) {
        std::string_view type = text(part, "type");
        if (type == "input_image" || type == "input_file" || type == "image_url") {
            if (std::string block = media_block(part); !block.empty()) {
                out.push_back(std::move(block));
            }
            continue;
        }
        std::string_view value = type == "refusal" ? text(part, "refusal") : text(part, "text");
        if (!value.empty()) {
            out.push_back(text_block(value));
        }
    }
}

void add_reasoning(Transcript &transcript, Element item) {
    std::string_view secret = text(item, "encrypted_content");
    std::string block;
    if (secret.rfind(signed_prefix, 0) == 0) {
        std::string thinking;
        Element summary;
        if (member(item, "summary", summary)) {
            thinking = joined_text(summary);
        }
        block = R"({"type":"thinking","thinking":)";
        append_string(block, thinking);
        block += ",\"signature\":";
        append_string(block, secret.substr(signed_prefix.size()));
        block += '}';
    } else if (secret.rfind(redacted_prefix, 0) == 0) {
        block = R"({"type":"redacted_thinking","data":)";
        append_string(block, secret.substr(redacted_prefix.size()));
        block += '}';
    } else {
        return;
    }
    transcript.add("assistant", std::move(block));
}

void add_output(Transcript &transcript, Element item) {
    std::string block = R"({"type":"tool_result","tool_use_id":)";
    append_string(block, text(item, "call_id"));
    Element output;
    std::vector<std::string> parts;
    if (member(item, "output", output)) {
        content_blocks(output, parts);
    }
    block += ",\"content\":";
    if (parts.empty()) {
        append_string(block, "(no output)");
    } else {
        block += '[';
        for (std::size_t index = 0; index < parts.size(); ++index) {
            block += index ? "," : "";
            block += parts[index];
        }
        block += ']';
    }
    block += '}';
    transcript.result(std::string(text(item, "call_id")), std::move(block));
}

void add_cache_mark(std::string &block) {
    if (block.find(R"("type":"thinking")") != std::string::npos ||
        block.find(R"("type":"redacted_thinking")") != std::string::npos) {
        return;
    }
    block.pop_back();
    block += R"(,"cache_control":{"type":"ephemeral"}})";
}

bool legacy_thinking(std::string_view model) {
    static constexpr std::string_view legacy[] = {"haiku-4-5", "sonnet-4-5", "opus-4-5", "opus-4-1",
                                                  "opus-4-2025", "sonnet-4-2025", "3-7", "3-5"};
    for (std::string_view marker : legacy) {
        if (model.find(marker) != std::string_view::npos) {
            return true;
        }
    }
    return false;
}

// The model's level nearest the one asked for: the next one up, else the
// highest it has.
std::string effort_level(std::string_view asked, const std::vector<std::string> &levels) {
    static constexpr std::string_view order[] = {"low", "medium", "high", "xhigh", "max"};
    std::size_t rank = 0;
    while (rank < std::size(order) && order[rank] != asked) {
        ++rank;
    }
    for (std::size_t at = rank; at < std::size(order); ++at) {
        for (const std::string &level : levels) {
            if (level == order[at]) {
                return level;
            }
        }
    }
    return levels.empty() ? std::string() : levels.back();
}

std::int64_t legacy_budget(std::string_view effort) {
    if (effort == "low") return 4000;
    if (effort == "medium") return 12000;
    if (effort == "high") return 24000;
    return 32000;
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
        list += list.empty() ? "{" : ",{";
        append_key(list, "name");
        append_string(list, text(tool, "name"));
        std::string description = custom ? custom_tool_description(tool) : std::string(text(tool, "description"));
        if (!description.empty()) {
            list += ",\"description\":";
            append_string(list, description);
        }
        Element schema;
        list += ",\"input_schema\":";
        list += custom                                                    ? custom_tool_parameters
                : member(tool, "parameters", schema) && schema.is_object() ? raw(schema)
                                                                           : R"({"type":"object","properties":{}})";
        list += '}';
    }
    if (list.empty()) {
        return;
    }
    body += ",\"tools\":[" + list + "]";
    Element choice;
    bool serial = member(request, "parallel_tool_calls", choice) && choice.is_bool() && !choice.get_bool().value_unsafe();
    std::string mode = R"({"type":"auto")";
    if (member(request, "tool_choice", choice)) {
        std::string_view value = is_string(choice) ? choice.get_string().value_unsafe() : text(choice, "type");
        if (value == "required") {
            mode = R"({"type":"any")";
        } else if (value == "none") {
            mode = R"({"type":"none")";
        } else if (value == "function") {
            mode = R"({"type":"tool","name":)";
            append_string(mode, text(choice, "name"));
        }
    }
    if (serial && mode != R"({"type":"none")") {
        mode += R"(,"disable_parallel_tool_use":true)";
    }
    body += ",\"tool_choice\":" + mode + "}";
}

}  // namespace

bool build_anthropic(Element request, const Call &call, Outbound &out, std::string &error) {
    Transcript transcript;
    std::vector<std::string> system;
    bool oauth = call.key.oauth();
    if (oauth) {
        system.push_back(text_block(claude_code_identity));
    }
    if (std::string_view instructions = text(request, "instructions"); !instructions.empty()) {
        system.push_back(text_block(instructions));
    }
    Element input;
    if (!member(request, "input", input)) {
        error = "input is required";
        return false;
    }
    if (is_string(input)) {
        transcript.add("user", text_block(input.get_string().value_unsafe()));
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
                std::vector<std::string> blocks;
                if (member(item, "content", content)) {
                    content_blocks(content, blocks);
                }
                std::string_view target = role == "system" || role == "developer" ? "system"
                                          : role == "assistant"                   ? "assistant"
                                                                                  : "user";
                for (std::string &block : blocks) {
                    if (target == "system") {
                        system.push_back(std::move(block));
                    } else {
                        transcript.add(target, std::move(block));
                    }
                }
            } else if (type == "reasoning") {
                add_reasoning(transcript, item);
            } else if (type == "function_call" || type == "custom_tool_call") {
                std::string block = R"({"type":"tool_use","id":)";
                append_string(block, text(item, "call_id"));
                block += ",\"name\":";
                append_string(block, text(item, "name"));
                block += ",\"input\":" +
                         (type == "custom_tool_call" ? custom_call_arguments(item)
                                                     : object_or_empty(text(item, "arguments"))) +
                         "}";
                transcript.use(std::string(text(item, "call_id")), std::move(block));
            } else if ((type == "function_call_output" || type == "custom_tool_call_output") &&
                       calls.count(std::string(text(item, "call_id")))) {
                add_output(transcript, item);
            }
        }
    }
    transcript.close_open_uses();
    if (transcript.messages.empty()) {
        error = "the request has no messages for Claude";
        return false;
    }

    std::int64_t max_tokens = integer(request, "max_output_tokens", 0);
    if (max_tokens <= 0) {
        max_tokens = call.max_output > 0 ? call.max_output : default_max_output;
    }
    std::string_view effort = effort_of(request);
    bool thinking = !effort.empty() && effort != "none" && effort != "minimal";

    std::string body = "{\"model\":";
    append_string(body, call.model);
    body += ",\"stream\":true";
    if (!system.empty()) {
        add_cache_mark(system.back());
        body += ",\"system\":[";
        for (std::size_t index = 0; index < system.size(); ++index) {
            body += index ? "," : "";
            body += system[index];
        }
        body += ']';
    }
    Message &last = transcript.messages.back();
    if (!last.blocks.empty()) {
        add_cache_mark(last.blocks.back());
    }
    body += ",\"messages\":[";
    for (std::size_t index = 0; index < transcript.messages.size(); ++index) {
        const Message &message = transcript.messages[index];
        body += index ? ",{\"role\":\"" : "{\"role\":\"";
        body += message.role + "\",\"content\":[";
        for (std::size_t block = 0; block < message.blocks.size(); ++block) {
            body += block ? "," : "";
            body += message.blocks[block];
        }
        body += "]}";
    }
    body += ']';
    write_tools(request, body);

    std::string output_config;
    Reasoning reasoning = call.reasoning;
    if (!reasoning.known) {
        reasoning.budget = legacy_thinking(call.model);
        reasoning.adaptive = !reasoning.budget;
        if (reasoning.adaptive) {
            reasoning.efforts = {"low", "medium", "high", "max"};
        }
    }
    bool thinks = reasoning.adaptive || reasoning.budget;
    if (reasoning.always && !thinking) {
        effort = "low";
        thinking = true;
    }
    if (!effort.empty() && !thinking && thinks) {
        body += R"(,"thinking":{"type":"disabled"})";
    }
    if (thinking && thinks) {
        std::string level = effort_level(effort, reasoning.efforts);
        if (reasoning.adaptive) {
            body += R"(,"thinking":{"type":"adaptive","display":"summarized"})";
        } else {
            std::int64_t budget = std::max<std::int64_t>(1024, std::min(legacy_budget(effort), max_tokens - 1024));
            max_tokens = std::max(max_tokens, budget + 1024);
            body += R"(,"thinking":{"type":"enabled","budget_tokens":)" + std::to_string(budget) + "}";
        }
        if (!level.empty()) {
            output_config = "\"effort\":";
            append_string(output_config, level);
        }
    } else {
        Element value;
        if (member(request, "temperature", value) && value.is_number()) {
            body += ",\"temperature\":" + raw(value);
        } else if (member(request, "top_p", value) && value.is_number()) {
            body += ",\"top_p\":" + raw(value);
        }
    }
    Element format;
    Element text_options;
    if (member(request, "text", text_options) && member(text_options, "format", format) &&
        text(format, "type") == "json_schema") {
        Element schema;
        if (member(format, "schema", schema)) {
            output_config += output_config.empty() ? "" : ",";
            output_config += R"("format":{"type":"json_schema","schema":)" + raw(schema) + "}";
        }
    }
    if (!output_config.empty()) {
        body += ",\"output_config\":{" + output_config + "}";
    }
    body += ",\"max_tokens\":" + std::to_string(max_tokens);
    body += R"(,"fallbacks":"default")";
    body += "}";

    std::string_view base = call.spec.base_url;
    out.url = call.spec.base_url + (base.size() >= 3 && base.substr(base.size() - 3) == "/v1" ? "/messages" : "/v1/messages");
    out.body = std::move(body);
    out.headers = {"anthropic-version: 2023-06-01", "Content-Type: application/json", "Accept: text/event-stream"};
    std::string beta = "server-side-fallback-2026-07-01";
    if (oauth) {
        out.headers.push_back("Authorization: Bearer " + call.key.secret());
        beta += ",oauth-2025-04-20";
    } else {
        out.headers.push_back("x-api-key: " + call.key.secret());
    }
    out.headers.push_back("anthropic-beta: " + beta);
    for (const auto &[name, value] : call.spec.headers) {
        out.headers.push_back(name + ": " + value);
    }
    return true;
}

namespace {

class AnthropicDecoder : public BuiltDecoder {
public:
    using BuiltDecoder::BuiltDecoder;

    void event(std::string_view, std::string_view data) override {
        if (builder_.ended()) {
            return;
        }
        Element event;
        if (event_parser().parse(data).get(event) != simdjson::SUCCESS) {
            return;
        }
        std::string_view type = text(event, "type");
        Usage &usage = builder_.usage();
        if (type == "message_start") {
            Element message;
            Element counts;
            if (member(event, "message", message)) {
                // When Anthropic routes to a fallback model, the actual model
                // that serves the response is in message.model.
                if (std::string_view actual = text(message, "model"); !actual.empty()) {
                    builder_.set_model(actual);
                }
                if (member(message, "usage", counts)) {
                    read_input(counts);
                    usage.output = integer(counts, "output_tokens", usage.output);
                }
            }
            builder_.start();
        } else if (type == "content_block_start") {
            Element block;
            if (!member(event, "content_block", block)) {
                return;
            }
            std::string_view kind = text(block, "type");
            signature_.clear();
            block_ = Block::Ignored;
            if (kind == "thinking") {
                block_ = Block::Thinking;
                builder_.reasoning(text(block, "thinking"));
            } else if (kind == "redacted_thinking") {
                block_ = Block::Thinking;
                builder_.reasoning_secret(std::string(redacted_prefix) + std::string(text(block, "data")));
            } else if (kind == "text") {
                block_ = Block::Text;
                builder_.text(text(block, "text"));
            } else if (kind == "tool_use") {
                block_ = Block::Tool;
                builder_.call(text(block, "id"), text(block, "name"));
            }
        } else if (type == "content_block_delta") {
            Element delta;
            if (!member(event, "delta", delta)) {
                return;
            }
            std::string_view kind = text(delta, "type");
            if (kind == "text_delta" && block_ == Block::Text) {
                builder_.text(text(delta, "text"));
            } else if (kind == "thinking_delta" && block_ == Block::Thinking) {
                builder_.reasoning(text(delta, "thinking"));
            } else if (kind == "signature_delta" && block_ == Block::Thinking) {
                signature_ += text(delta, "signature");
            } else if (kind == "input_json_delta" && block_ == Block::Tool) {
                builder_.call_arguments(text(delta, "partial_json"));
            }
        } else if (type == "content_block_stop") {
            if (block_ == Block::Thinking && !signature_.empty()) {
                builder_.reasoning_secret(std::string(signed_prefix) + signature_);
            }
            if (block_ != Block::Ignored) {
                builder_.close_item();
            }
            block_ = Block::Ignored;
        } else if (type == "message_delta") {
            Element delta;
            if (member(event, "delta", delta)) {
                if (std::string_view reason = text(delta, "stop_reason"); !reason.empty()) {
                    stop_reason_ = std::string(reason);
                }
            }
            Element counts;
            if (member(event, "usage", counts)) {
                usage.output = integer(counts, "output_tokens", usage.output);
                if (integer(counts, "input_tokens", -1) >= 0) {
                    read_input(counts);
                }
            }
        } else if (type == "message_stop") {
            finish();
        } else if (type == "error") {
            Element error;
            if (!member(event, "error", error)) {
                error = event;
            }
            fail(text(error, "type", "upstream_error"), text(error, "message", "Claude reported an error."));
        }
    }

    void end() override {
        if (!builder_.ended()) {
            if (stop_reason_.empty()) {
                fail("stream_ended", "Claude closed the stream before the response ended.");
            } else {
                finish();
            }
        }
    }

private:
    enum class Block { Ignored, Thinking, Text, Tool };

    void read_input(Element counts) {
        Usage &usage = builder_.usage();
        usage.known = true;
        std::int64_t cache_read = integer(counts, "cache_read_input_tokens");
        usage.input = integer(counts, "input_tokens") + cache_read + integer(counts, "cache_creation_input_tokens");
        usage.cached = cache_read;
    }

    void finish() {
        if (stop_reason_ == "max_tokens" || stop_reason_ == "model_context_window_exceeded") {
            builder_.finish("max_output_tokens");
        } else if (stop_reason_ == "refusal") {
            builder_.finish("content_filter");
        } else {
            builder_.finish();
        }
    }

    Block block_ = Block::Ignored;
    std::string signature_;
    std::string stop_reason_;
};

}  // namespace

std::unique_ptr<Decoder> anthropic_decoder(std::string model, EventSink sink) {
    return std::make_unique<AnthropicDecoder>(std::move(model), std::move(sink));
}

}  // namespace gateway
