// OpenRouter and OpenAI: both speak the chat-completions API, streamed as
// server-sent events.

#include <algorithm>
#include <cctype>
#include <cstring>
#include <string>
#include <vector>
#include <utility>

#include "gateway_http.h"
#include "harmony/reasoning_transfer.h"
#include "model_names.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {


using nlohmann::json;

json user_content(const Message &message) {
    bool has_image = false;
    for (const Attachment &attachment : message.attachments) {
        has_image = has_image || (!attachment.data.empty() && attachment.mime.rfind("image/", 0) == 0);
    }
    if (!has_image) {
        return message.content;
    }
    json parts = json::array();
    if (!message.content.empty()) {
        parts.push_back({{"type", "text"}, {"text", message.content}});
    }
    for (const Attachment &attachment : message.attachments) {
        if (!attachment.data.empty() && attachment.mime.rfind("image/", 0) == 0) {
            parts.push_back({{"type", "image_url"},
                             {"image_url", {{"url", "data:" + attachment.mime + ";base64," + attachment.data}}}});
        }
    }
    return parts;
}

json messages_json(const std::vector<Message> &messages, bool plain_reasoning, const std::string &reasoning_key) {
    json array = json::array();
    for (const Message &message : messages) {
        switch (message.role) {
        case Role::System:
            array.push_back({{"role", "system"}, {"content", message.content}});
            break;
        case Role::User:
            array.push_back({{"role", "user"}, {"content", user_content(message)}});
            break;
        case Role::Assistant: {
            json entry = {{"role", "assistant"}};
            std::string text;
            std::string reasoning;
            json tool_calls = json::array();
            for (const Output &output : message.outputs) {
                if (output.kind == Output::Kind::Text) {
                    text += output.text;
                } else if (output.kind == Output::Kind::Reason && plain_reasoning &&
                           output.full_reasoning && output.signature.empty()) {
                    reasoning += (reasoning.empty() ? "" : "\n\n") + output.text;
                } else if (output.kind == Output::Kind::Call) {
                    tool_calls.push_back({
                        {"id", output.call.id},
                        {"type", "function"},
                        {"function", {{"name", output.call.name}, {"arguments", output.call.input}}},
                    });
                }
            }
            entry["content"] = text;
            if (!reasoning.empty()) {
                entry[reasoning_key] = reasoning;
            }
            if (!tool_calls.empty()) {
                entry["tool_calls"] = tool_calls;
            }
            array.push_back(entry);
            break;
        }
        case Role::Tool:
            for (const ToolResult &result : message.results) {
                array.push_back({
                    {"role", "tool"},
                    {"tool_call_id", result.call_id},
                    {"content", result.failed ? result.error : result.output},
                });
            }
            break;
        }
    }
    return array;
}

json tools_json(const std::vector<ToolDef> &tools) {
    json array = json::array();
    for (const ToolDef &tool : tools) {
        json parameters = json::parse(tool.parameters, nullptr, false);
        if (parameters.is_discarded()) {
            parameters = json::object();
        }
        array.push_back({
            {"type", "function"},
            {"function", {{"name", tool.name}, {"description", tool.description}, {"parameters", parameters}}},
        });
    }
    return array;
}

std::string text_of(const json &value) {
    return value.is_string() ? value.get<std::string>() : "";
}

// An answer built up from its chunks.
struct Assembly {
    std::string text;
    std::string reasoning;
    std::vector<ToolCall> calls;
    std::string error;
    Usage usage;

    void chunk(const json &parsed, const StreamEvents *events) {
        if (parsed.contains("usage") && parsed["usage"].is_object()) {
            long long cached = token_count(parsed, {"usage", "prompt_tokens_details", "cached_tokens"});
            usage.cache_read = cached;
            usage.input = token_count(parsed, {"usage", "prompt_tokens"}) - cached;
            usage.output = token_count(parsed, {"usage", "completion_tokens"});
        }
        if (parsed.contains("error")) {
            const json &error_value = parsed["error"];
            error = error_value.is_object() ? error_value.value("message", "error") : error_value.dump();
            return;
        }
        if (!parsed.contains("choices") || !parsed["choices"].is_array() || parsed["choices"].empty()) {
            return;
        }
        const json &delta = parsed["choices"][0].value("delta", json::object());
        std::string piece = text_of(delta.value("content", json()));
        if (!piece.empty()) {
            text += piece;
            if (events && events->text) {
                events->text(piece);
            }
        }
        std::string thought = text_of(delta.value("reasoning", json()));
        if (thought.empty()) {
            thought = text_of(delta.value("reasoning_content", json()));
        }
        if (!thought.empty()) {
            reasoning += thought;
            if (events && events->reasoning) {
                events->reasoning(thought);
            }
        }
        if (delta.contains("tool_calls") && delta["tool_calls"].is_array()) {
            for (const json &call : delta["tool_calls"]) {
                std::size_t index = call.value("index", static_cast<std::size_t>(calls.size()));
                if (index > 256) {
                    continue;
                }
                if (calls.size() <= index) {
                    calls.resize(index + 1);
                }
                ToolCall &target = calls[index];
                target.id += text_of(call.value("id", json()));
                const json &function = call.value("function", json::object());
                target.name += text_of(function.value("name", json()));
                target.input += text_of(function.value("arguments", json()));
            }
        }
    }

    Response response() const {
        Response out;
        out.usage = usage;
        if (!reasoning.empty()) {
            Output output;
            output.kind = Output::Kind::Reason;
            output.text = reasoning;
            output.full_reasoning = true;
            out.outputs.push_back(std::move(output));
        }
        if (!text.empty()) {
            Output output;
            output.kind = Output::Kind::Text;
            output.text = text;
            out.outputs.push_back(std::move(output));
        }
        for (const ToolCall &call : calls) {
            if (call.name.empty()) {
                continue;
            }
            Output output;
            output.kind = Output::Kind::Call;
            output.call = call;
            if (output.call.input.empty()) {
                output.call.input = "{}";
            }
            out.outputs.push_back(std::move(output));
        }
        return out;
    }
};

class ChatCompletionsBackend : public Backend {
public:
    ChatCompletionsBackend(std::string name, std::string title, std::string base_url,
                           std::string api_key, std::string default_model)
        : name_(std::move(name)), title_(std::move(title)), base_url_(std::move(base_url)),
          api_key_(std::move(api_key)), default_model_(std::move(default_model)) {}

    std::string name() const override { return name_; }
    std::string title() const override { return title_; }
    std::string default_model() const override { return default_model_; }

    GenerateResult generate(const Request &request, const StreamEvents *events) const override {
        bool open_router = name_ == "openrouter";
        std::string model = request.model.empty() ? default_model_ : request.model;
        bool plain_reasoning = model_accepts_plain_reasoning(name_, model);
        json body = {
            {"model", model},
            {"messages", messages_json(request.messages, plain_reasoning,
                                        open_router ? "reasoning" : "reasoning_content")},
            {"stream", true},
            {"stream_options", {{"include_usage", true}}},
        };
        if (!request.tools.empty()) {
            body["tools"] = tools_json(request.tools);
        }
        if (!request.reasoning.empty() && request.reasoning != "instant") {
            if (open_router) {
                body["reasoning"] = {{"effort", request.reasoning}};
            } else {
                body["reasoning_effort"] = request.reasoning;
            }
        } else if (request.reasoning == "instant" && open_router) {
            body["reasoning"] = {{"enabled", false}};
        }
        if (request.max_tokens > 0) {
            body[open_router ? "max_tokens" : "max_completion_tokens"] = request.max_tokens;
        }

        Assembly assembly;
        SseHandler on_event = [&](const std::string &, const std::string &data) {
            if (data == "[DONE]") {
                return;
            }
            json parsed = json::parse(data, nullptr, false);
            if (!parsed.is_discarded() && parsed.is_object()) {
                assembly.chunk(parsed, events);
            }
        };
        std::function<bool()> cancelled = events ? events->cancelled : std::function<bool()>();
        HttpResult result = http_post_stream(base_url_ + "/chat/completions", headers(),
                                             body.dump(), on_event, cancelled);
        GenerateResult out;
        if (result.cancelled) {
            out.ok = true;
            out.cancelled = true;
            out.response = assembly.response();
            return out;
        }
        if (!result.reached || result.status < 200 || result.status >= 300) {
            out.error = http_error(result);
            return out;
        }
        if (!assembly.error.empty()) {
            out.error = {AIError::Kind::ServiceError, assembly.error, 0};
            return out;
        }
        out.ok = true;
        out.response = assembly.response();
        return out;
    }

    std::vector<ModelInfo> fetch_models() const override {
        std::vector<ModelInfo> models;
        HttpResult result = http_get(base_url_ + "/models", headers(), 15);
        json parsed = json::parse(result.body, nullptr, false);
        if (result.status != 200 || parsed.is_discarded() || !parsed.contains("data")) {
            return models;
        }
        for (const json &entry : parsed["data"]) {
            ModelInfo model;
            model.id = entry.value("id", "");
            if (model.id.empty() || !chat_model(model.id)) {
                continue;
            }
            model.display_name = entry.value("name", model.id);
            std::size_t slash = model.id.find('/');
            model.vendor = slash == std::string::npos ? title_ : model.id.substr(0, slash);
            if (std::size_t vendor_end = model.display_name.find(": "); vendor_end != std::string::npos) {
                model.vendor = model.display_name.substr(0, vendor_end);
                model.display_name = model.display_name.substr(vendor_end + 2);
            }
            const json &parameters = entry.value("supported_parameters", json::array());
            bool reasons = std::find(parameters.begin(), parameters.end(), "reasoning") != parameters.end();
            if (reasons || (name_ == "openai" && model.id[0] == 'o')) {
                model.reasoning_efforts = {"instant", "low", "medium", "high"};
            }
            models.push_back(std::move(model));
        }
        return models;
    }

private:
    bool chat_model(const std::string &id) const {
        if (name_ != "openai") {
            return chat_capable(id);
        }
        bool chat = id.rfind("gpt-", 0) == 0 || id.rfind("o1", 0) == 0 || id.rfind("o3", 0) == 0 ||
                    id.rfind("o4", 0) == 0 || id.rfind("chatgpt", 0) == 0;
        bool other = id.find("audio") != std::string::npos || id.find("realtime") != std::string::npos ||
                     id.find("transcribe") != std::string::npos || id.find("tts") != std::string::npos ||
                     id.find("image") != std::string::npos || id.find("search") != std::string::npos;
        return chat && !other;
    }

    std::vector<std::string> headers() const {
        std::vector<std::string> out = {"Content-Type: application/json",
                                        "Authorization: Bearer " + api_key_};
        if (name_ == "openrouter") {
            out.push_back("HTTP-Referer: https://harmony.local");
            out.push_back("X-Title: Harmony");
        }
        return out;
    }

    std::string name_;
    std::string title_;
    std::string base_url_;
    std::string api_key_;
    std::string default_model_;
};

}  // namespace

std::unique_ptr<Backend> open_router_backend(std::string api_key, std::string base_url,
                                             std::string model) {
    return std::make_unique<ChatCompletionsBackend>(
        "openrouter", "OpenRouter", base_url.empty() ? "https://openrouter.ai/api/v1" : base_url,
        std::move(api_key), model.empty() ? "nvidia/nemotron-3-super-120b-a12b:free" : model);
}

std::unique_ptr<Backend> openai_backend(std::string api_key, std::string base_url,
                                        std::string model) {
    return std::make_unique<ChatCompletionsBackend>(
        "openai", "OpenAI", base_url.empty() ? "https://api.openai.com/v1" : base_url,
        std::move(api_key), model.empty() ? "gpt-4.1" : model);
}

}  // namespace harmony
