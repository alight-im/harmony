// Anthropic, over the Messages API, streamed as server-sent events.

#include <algorithm>
#include <map>
#include <utility>

#include "gateway_http.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

json object_or_empty(const std::string &text) {
    json parsed = json::parse(text, nullptr, false);
    return parsed.is_object() ? parsed : json::object();
}

void append_turn(json &messages, const std::string &role, json blocks) {
    if (blocks.empty()) {
        return;
    }
    if (!messages.empty() && messages.back()["role"] == role) {
        for (json &block : blocks) {
            messages.back()["content"].push_back(std::move(block));
        }
        return;
    }
    messages.push_back({{"role", role}, {"content", std::move(blocks)}});
}

// The conversation as Messages API turns. System text is lifted out; tool
// results become a user turn; turns of the same role are merged, since the API
// wants them to alternate.
json messages_json(const std::vector<Message> &messages, std::string &system) {
    json out = json::array();
    for (const Message &message : messages) {
        json blocks = json::array();
        switch (message.role) {
        case Role::System:
            system += (system.empty() ? "" : "\n\n") + message.content;
            break;
        case Role::User:
            for (const Attachment &attachment : message.attachments) {
                if (!attachment.data.empty() && attachment.mime.rfind("image/", 0) == 0) {
                    blocks.push_back({{"type", "image"},
                                      {"source", {{"type", "base64"},
                                                  {"media_type", attachment.mime},
                                                  {"data", attachment.data}}}});
                }
            }
            // An image on its own is a complete message; only fall back to
            // text when there is nothing else to send.
            if (!message.content.empty() || blocks.empty()) {
                blocks.push_back({{"type", "text"}, {"text", message.content.empty() ? " " : message.content}});
            }
            append_turn(out, "user", std::move(blocks));
            break;
        case Role::Assistant:
            for (const Output &output : message.outputs) {
                if (output.kind == Output::Kind::Reason && !output.signature.empty() &&
                    output.origin != "responses") {
                    blocks.push_back({{"type", "thinking"},
                                      {"thinking", output.text},
                                      {"signature", output.signature}});
                } else if (output.kind == Output::Kind::Text && !output.text.empty()) {
                    blocks.push_back({{"type", "text"}, {"text", output.text}});
                } else if (output.kind == Output::Kind::Call) {
                    blocks.push_back({{"type", "tool_use"},
                                      {"id", output.call.id},
                                      {"name", output.call.name},
                                      {"input", object_or_empty(output.call.input)}});
                }
            }
            append_turn(out, "assistant", std::move(blocks));
            break;
        case Role::Tool:
            for (const ToolResult &result : message.results) {
                blocks.push_back({{"type", "tool_result"},
                                  {"tool_use_id", result.call_id},
                                  {"content", result.failed ? result.error : result.output},
                                  {"is_error", result.failed}});
            }
            append_turn(out, "user", std::move(blocks));
            break;
        }
    }
    return out;
}

int thinking_budget(const std::string &reasoning) {
    if (reasoning == "low") {
        return 2048;
    }
    if (reasoning == "medium") {
        return 8192;
    }
    if (reasoning == "high") {
        return 24576;
    }
    return reasoning == "xhigh" || reasoning == "max" ? 32000 : 0;
}

// Models from before adaptive thinking take a fixed token budget instead.
bool budget_thinking(const std::string &model) {
    for (const char *marker : {"haiku-4-5", "sonnet-4-5", "opus-4-5", "opus-4-1", "3-7", "3-5"}) {
        if (model.find(marker) != std::string::npos) {
            return true;
        }
    }
    return false;
}

// Models whose thinking can't be turned off; the API rejects "disabled".
bool always_thinks(const std::string &model) {
    return model.find("opus-5-5") != std::string::npos || model.find("fable-5") != std::string::npos ||
           model.find("mythos-5") != std::string::npos;
}

void add_thinking(const Request &request, const std::string &model, json &body, int &max_tokens) {
    std::string level = request.reasoning;
    if (level == "instant" && always_thinks(model)) {
        level = "low";
    } else if (level == "instant") {
        body["thinking"] = {{"type", "disabled"}};
        return;
    }
    int budget = thinking_budget(level);
    if (budget == 0) {
        return;
    }
    if (budget_thinking(model)) {
        body["thinking"] = {{"type", "enabled"}, {"budget_tokens", budget}};
        max_tokens += budget;
        return;
    }
    bool four_six = model.find("-4-6") != std::string::npos;
    if (level == "xhigh" && four_six) {
        level = "max";
    }
    body["thinking"] = {{"type", "adaptive"}, {"display", "summarized"}};
    body["output_config"] = {{"effort", level}};
}

class AnthropicBackend : public Backend {
public:
    AnthropicBackend(std::string api_key, std::string base_url, std::string model)
        : api_key_(std::move(api_key)),
          base_url_(base_url.empty() ? "https://api.anthropic.com/v1" : std::move(base_url)),
          model_(model.empty() ? "claude-sonnet-5" : std::move(model)) {}

    std::string name() const override { return "anthropic"; }
    std::string title() const override { return "Anthropic"; }
    std::string default_model() const override { return model_; }

    GenerateResult generate(const Request &request, const StreamEvents *events) const override {
        std::string system;
        json body = {
            {"model", request.model.empty() ? default_model() : request.model},
            {"messages", messages_json(request.messages, system)},
            {"stream", true},
        };
        int max_tokens = request.max_tokens > 0 ? request.max_tokens : 16000;
        add_thinking(request, body["model"].get<std::string>(), body, max_tokens);
        body["max_tokens"] = max_tokens;
        if (!system.empty()) {
            body["system"] = system;
        }
        if (!request.tools.empty()) {
            json tools = json::array();
            for (const ToolDef &tool : request.tools) {
                tools.push_back({{"name", tool.name},
                                 {"description", tool.description},
                                 {"input_schema", object_or_empty(tool.parameters)}});
            }
            body["tools"] = tools;
        }

        std::map<int, Output> blocks;
        std::string error;
        Usage usage;
        SseHandler on_event = [&](const std::string &, const std::string &data) {
            json parsed = json::parse(data, nullptr, false);
            if (parsed.is_discarded() || !parsed.is_object()) {
                return;
            }
            std::string type = parsed.value("type", "");
            int index = parsed.value("index", 0);
            const json &counts = type == "message_start" && parsed.contains("message") ? parsed["message"] : parsed;
            if (counts.contains("usage")) {
                usage.input = std::max(usage.input, token_count(counts, {"usage", "input_tokens"}));
                usage.cache_read = std::max(usage.cache_read, token_count(counts, {"usage", "cache_read_input_tokens"}));
                usage.cache_write =
                    std::max(usage.cache_write, token_count(counts, {"usage", "cache_creation_input_tokens"}));
                usage.output = std::max(usage.output, token_count(counts, {"usage", "output_tokens"}));
            }
            if (type == "content_block_start") {
                const json &block = parsed.value("content_block", json::object());
                std::string kind = block.value("type", "");
                Output output;
                if (kind == "tool_use") {
                    output.kind = Output::Kind::Call;
                    output.call.id = block.value("id", "");
                    output.call.name = block.value("name", "");
                } else if (kind == "thinking") {
                    output.kind = Output::Kind::Reason;
                    output.origin = "anthropic";
                    output.full_reasoning = true;
                } else {
                    output.kind = Output::Kind::Text;
                }
                blocks[index] = std::move(output);
            } else if (type == "content_block_delta") {
                const json &delta = parsed.value("delta", json::object());
                std::string kind = delta.value("type", "");
                Output &output = blocks[index];
                if (kind == "text_delta") {
                    std::string piece = delta.value("text", "");
                    output.text += piece;
                    if (events && events->text) {
                        events->text(piece);
                    }
                } else if (kind == "thinking_delta") {
                    std::string piece = delta.value("thinking", "");
                    output.text += piece;
                    if (events && events->reasoning) {
                        events->reasoning(piece);
                    }
                } else if (kind == "signature_delta") {
                    output.signature += delta.value("signature", "");
                } else if (kind == "input_json_delta") {
                    output.call.input += delta.value("partial_json", "");
                }
            } else if (type == "error") {
                error = parsed.value("error", json::object()).value("message", "error");
            }
        };
        std::function<bool()> cancelled = events ? events->cancelled : std::function<bool()>();
        HttpResult result = http_post_stream(base_url_ + "/messages", headers(),
                                             body.dump(), on_event, cancelled);
        GenerateResult out;
        if (!result.cancelled && (!result.reached || result.status < 200 || result.status >= 300)) {
            out.error = http_error(result);
            return out;
        }
        if (!error.empty() && !result.cancelled) {
            out.error = {AIError::Kind::ServiceError, error, 0};
            return out;
        }
        out.ok = true;
        out.cancelled = result.cancelled;
        out.response.usage = usage;
        for (auto &[index, output] : blocks) {
            if (output.kind == Output::Kind::Call && output.call.input.empty()) {
                output.call.input = "{}";
            }
            if (output.kind == Output::Kind::Text && output.text.empty()) {
                continue;
            }
            out.response.outputs.push_back(std::move(output));
        }
        return out;
    }

    std::vector<ModelInfo> fetch_models() const override {
        std::vector<ModelInfo> models;
        HttpResult result = http_get(base_url_ + "/models?limit=100", headers(), 15);
        json parsed = json::parse(result.body, nullptr, false);
        if (result.status != 200 || parsed.is_discarded() || !parsed.contains("data")) {
            return models;
        }
        for (const json &entry : parsed["data"]) {
            ModelInfo model;
            model.id = entry.value("id", "");
            model.display_name = entry.value("display_name", model.id);
            model.vendor = "Anthropic";
            model.reasoning_efforts = budget_thinking(model.id)
                                          ? std::vector<std::string>{"instant", "low", "medium", "high"}
                                          : std::vector<std::string>{"instant", "low", "medium", "high", "max"};
            if (model.id.find("-4-6") == std::string::npos && !budget_thinking(model.id)) {
                model.reasoning_efforts.insert(model.reasoning_efforts.end() - 1, "xhigh");
            }
            if (always_thinks(model.id)) {
                model.reasoning_efforts.erase(model.reasoning_efforts.begin());
            }
            if (!model.id.empty()) {
                models.push_back(std::move(model));
            }
        }
        return models;
    }

private:
    std::vector<std::string> headers() const {
        return {"Content-Type: application/json", "x-api-key: " + api_key_,
                "anthropic-version: 2023-06-01"};
    }

    std::string api_key_;
    std::string base_url_;
    std::string model_;
};

}  // namespace

std::unique_ptr<Backend> anthropic_backend(std::string api_key, std::string base_url,
                                           std::string model) {
    return std::make_unique<AnthropicBackend>(std::move(api_key), std::move(base_url), std::move(model));
}

}  // namespace harmony
