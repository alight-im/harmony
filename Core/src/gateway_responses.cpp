// The Harmony gateway: the Responses API, streamed as server-sent events.
// The gateway turns it into whatever each provider speaks, and hands back
// reasoning as opaque items the next turn returns unchanged.

#include <set>
#include <string>
#include <utility>
#include <vector>

#include "gateway_http.h"
#include "model_names.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

constexpr const char *origin = "responses";

json user_item(const Message &message) {
    json content = json::array();
    if (!message.content.empty()) {
        content.push_back({{"type", "input_text"}, {"text", message.content}});
    }
    for (const Attachment &attachment : message.attachments) {
        if (!attachment.data.empty() && attachment.mime.rfind("image/", 0) == 0) {
            content.push_back({{"type", "input_image"},
                               {"image_url", "data:" + attachment.mime + ";base64," + attachment.data}});
        }
    }
    if (content.empty()) {
        content.push_back({{"type", "input_text"}, {"text", message.content}});
    }
    return {{"type", "message"}, {"role", "user"}, {"content", content}};
}

// The tools offered freeform, and the calls made to them so far, which go
// back as custom tool calls and outputs instead of function ones.
struct Freeform {
    std::set<std::string> tools;
    std::set<std::string> calls;
};

json call_item(const ToolCall &call, Freeform &freeform) {
    if (freeform.tools.count(call.name)) {
        json args = json::parse(call.input, nullptr, false);
        std::string text = args.is_object() && args.contains("input") && args["input"].is_string()
                               ? args["input"].get<std::string>()
                               : call.input;
        freeform.calls.insert(call.id);
        return {{"type", "custom_tool_call"}, {"call_id", call.id}, {"name", call.name}, {"input", text}};
    }
    return {{"type", "function_call"},
            {"call_id", call.id},
            {"name", call.name},
            {"arguments", call.input.empty() ? "{}" : call.input}};
}

void add_outputs(const Message &message, json &input, Freeform &freeform) {
    for (const Output &output : message.outputs) {
        switch (output.kind) {
        case Output::Kind::Reason:
            if (output.origin == origin && !output.signature.empty()) {
                input.push_back({{"type", "reasoning"},
                                 {"summary", output.text.empty()
                                                 ? json::array()
                                                 : json::array({{{"type", "summary_text"}, {"text", output.text}}})},
                                 {"encrypted_content", output.signature}});
            }
            break;
        case Output::Kind::Text:
            if (!output.text.empty()) {
                json item = {{"type", "message"},
                             {"role", "assistant"},
                             {"content", json::array({{{"type", "output_text"}, {"text", output.text}}})}};
                if (!output.phase.empty()) {
                    item["phase"] = output.phase;
                }
                input.push_back(std::move(item));
            }
            break;
        case Output::Kind::Call:
            input.push_back(call_item(output.call, freeform));
            break;
        }
    }
}

json request_json(const Request &request, const std::string &model) {
    std::string instructions;
    json input = json::array();
    Freeform freeform;
    for (const ToolDef &tool : request.tools) {
        if (!tool.grammar.empty()) {
            freeform.tools.insert(tool.name);
        }
    }
    for (const Message &message : request.messages) {
        switch (message.role) {
        case Role::System:
            instructions += (instructions.empty() ? "" : "\n\n") + message.content;
            break;
        case Role::User:
            input.push_back(user_item(message));
            break;
        case Role::Assistant:
            add_outputs(message, input, freeform);
            break;
        case Role::Tool:
            for (const ToolResult &result : message.results) {
                bool custom = freeform.calls.count(result.call_id) > 0;
                input.push_back({{"type", custom ? "custom_tool_call_output" : "function_call_output"},
                                 {"call_id", result.call_id},
                                 {"output", result.failed ? result.error : result.output}});
            }
            break;
        }
    }
    json body = {{"model", model}, {"input", input}, {"stream", true}, {"store", false}};
    if (!instructions.empty()) {
        body["instructions"] = instructions;
    }
    if (!request.tools.empty()) {
        json tools = json::array();
        for (const ToolDef &tool : request.tools) {
            if (!tool.grammar.empty()) {
                tools.push_back({{"type", "custom"},
                                 {"name", tool.name},
                                 {"description", tool.freeform_description.empty() ? tool.description
                                                                                   : tool.freeform_description},
                                 {"format", {{"type", "grammar"}, {"syntax", "lark"}, {"definition", tool.grammar}}}});
                continue;
            }
            json parameters = json::parse(tool.parameters, nullptr, false);
            tools.push_back({{"type", "function"},
                             {"name", tool.name},
                             {"description", tool.description},
                             {"parameters", parameters.is_discarded() ? json::object() : parameters}});
        }
        body["tools"] = tools;
    }
    if (request.reasoning == "instant") {
        body["reasoning"] = {{"effort", "none"}};
    } else if (request.reasoning == "minimal" || request.reasoning == "low" || request.reasoning == "medium" ||
               request.reasoning == "high" || request.reasoning == "xhigh" || request.reasoning == "max") {
        body["reasoning"] = {{"effort", request.reasoning}, {"summary", "auto"}};
    }
    if (request.max_tokens > 0) {
        body["max_output_tokens"] = request.max_tokens;
    }
    return body;
}

// A string field, or nothing when it is missing or null.
std::string field(const json &object, const char *key) {
    auto found = object.find(key);
    return found != object.end() && found->is_string() ? found->get<std::string>() : std::string();
}

std::string joined(const json &parts, const char *type) {
    std::string out;
    if (!parts.is_array()) {
        return out;
    }
    for (const json &part : parts) {
        if (part.is_object() && field(part, "type") == type) {
            out += (out.empty() ? "" : "\n\n") + field(part, "text");
        }
    }
    return out;
}

// The answer, built from finished output items; the text still streaming
// is kept too, for a turn cut short.
struct Assembly {
    std::vector<Output> outputs;
    std::string partial_text;
    std::string partial_reasoning;
    bool partial_reasoning_full = false;
    std::string error;
    // The gateway's code for a stream that failed partway, like
    // "overloaded_error" or "stream_ended".
    std::string error_code;
    Usage usage;
    // The model that actually served the response (from response.model).
    std::string actual_model;

    void event(const std::string &type, const json &data, const StreamEvents *events) {
        if (type == "response.output_text.delta") {
            std::string piece = field(data, "delta");
            partial_text += piece;
            if (events && events->text && !piece.empty()) {
                events->text(piece);
            }
        } else if (type == "response.reasoning_summary_text.delta" || type == "response.reasoning_text.delta") {
            std::string piece = field(data, "delta");
            partial_reasoning += piece;
            partial_reasoning_full = partial_reasoning_full || type == "response.reasoning_text.delta";
            if (events && events->reasoning && !piece.empty()) {
                events->reasoning(piece);
            }
        } else if (type == "response.reasoning_summary_part.added" && !partial_reasoning.empty()) {
            partial_reasoning += "\n\n";
            if (events && events->reasoning) {
                events->reasoning("\n\n");
            }
        } else if (type == "response.output_item.done") {
            item(data.value("item", json::object()));
        } else if (type == "response.completed" || type == "response.incomplete") {
            long long cached = token_count(data, {"response", "usage", "input_tokens_details", "cached_tokens"});
            usage.cache_read = cached;
            usage.input = token_count(data, {"response", "usage", "input_tokens"}) - cached;
            usage.output = token_count(data, {"response", "usage", "output_tokens"});
            std::string model = field(data.value("response", json::object()), "model");
            if (!model.empty()) {
                actual_model = model;
            }
        } else if (type == "response.failed" || type == "response.incomplete") {
            const json &response = data.value("response", json::object());
            const json &failure = response.value("error", json());
            if (failure.is_object()) {
                error = field(failure, "message");
                error = error.empty() ? "the response failed" : error;
                error_code = field(failure, "code");
            } else if (type == "response.incomplete") {
                // A content_filter or max_output_tokens stop with no error
                // object: the reason sits in incomplete_details.
                std::string reason = field(response.value("incomplete_details", json::object()), "reason");
                if (reason == "content_filter") {
                    error = "The model refused this request.";
                    error_code = "content_filter";
                } else if (!reason.empty()) {
                    error = "The response was incomplete (" + reason + ").";
                    error_code = reason;
                }
            } else if (type == "response.failed") {
                error = "the response failed";
            }
        } else if (type == "error") {
            error = field(data, "message");
            error = error.empty() ? data.dump() : error;
            error_code = field(data, "code");
        }
    }

    void item(const json &value) {
        std::string type = field(value, "type");
        Output output;
        if (type == "message") {
            output.kind = Output::Kind::Text;
            output.text = joined(value.value("content", json::array()), "output_text");
            output.phase = field(value, "phase");
            partial_text.clear();
            if (output.text.empty()) {
                return;
            }
        } else if (type == "reasoning") {
            output.kind = Output::Kind::Reason;
            std::string full = joined(value.value("content", json::array()), "reasoning_text");
            if (!full.empty()) {
                output.text = std::move(full);
                output.full_reasoning = true;
            } else {
                output.text = joined(value.value("summary", json::array()), "summary_text");
            }
            output.signature = field(value, "encrypted_content");
            output.origin = origin;
            partial_reasoning.clear();
            partial_reasoning_full = false;
        } else if (type == "function_call") {
            output.kind = Output::Kind::Call;
            output.call.id = field(value, "call_id");
            output.call.name = field(value, "name");
            output.call.input = field(value, "arguments");
            if (output.call.input.empty()) {
                output.call.input = "{}";
            }
        } else if (type == "custom_tool_call") {
            // Freeform input reaches the tool the way its function form would.
            output.kind = Output::Kind::Call;
            output.call.id = field(value, "call_id");
            output.call.name = field(value, "name");
            output.call.input = json{{"input", field(value, "input")}}.dump();
        } else {
            return;
        }
        outputs.push_back(std::move(output));
    }

    Response response(bool cut_short) const {
        Response out;
        out.outputs = outputs;
        out.usage = usage;
        out.model = actual_model;
        if (cut_short && !partial_reasoning.empty()) {
            Output output;
            output.kind = Output::Kind::Reason;
            output.text = partial_reasoning;
            output.full_reasoning = partial_reasoning_full;
            output.origin = origin;
            out.outputs.push_back(std::move(output));
        }
        if (cut_short && !partial_text.empty()) {
            Output output;
            output.kind = Output::Kind::Text;
            output.text = partial_text;
            out.outputs.push_back(std::move(output));
        }
        return out;
    }
};

class ResponsesBackend : public Backend {
public:
    ResponsesBackend(std::string base_url, std::string api_key, std::string default_model)
        : base_url_(std::move(base_url)), api_key_(std::move(api_key)), default_model_(std::move(default_model)) {}

    std::string name() const override { return "gateway"; }
    std::string title() const override { return "Harmony Gateway"; }
    std::string default_model() const override { return default_model_; }

    GenerateResult generate(const Request &request, const StreamEvents *events) const override {
        json body = request_json(request, request.model.empty() ? default_model_ : request.model);
        Assembly assembly;
        SseHandler on_event = [&](const std::string &event, const std::string &data) {
            json parsed = json::parse(data, nullptr, false);
            if (parsed.is_discarded() || !parsed.is_object()) {
                return;
            }
            assembly.event(event.empty() ? field(parsed, "type") : event, parsed, events);
        };
        std::function<bool()> cancelled = events ? events->cancelled : std::function<bool()>();
        HttpResult result = http_post_stream(base_url_ + "/responses", headers(), body.dump(), on_event, cancelled);
        GenerateResult out;
        if (result.cancelled) {
            out.ok = true;
            out.cancelled = true;
            out.response = assembly.response(true);
            return out;
        }
        if (!result.reached || result.status < 200 || result.status >= 300) {
            out.error = http_error(result);
            return out;
        }
        if (!assembly.error.empty()) {
            out.error = {AIError::Kind::ServiceError, assembly.error, 0, assembly.error_code};
            return out;
        }
        out.ok = true;
        out.response = assembly.response(false);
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
            if (model.id.empty() || !chat_capable(model.id)) {
                continue;
            }
            // Ids are "provider:model"; the provider is the vendor.
            model.vendor = entry.value("owned_by", model.id.substr(0, model.id.find(':')));
            model.display_name = pretty_model_name(model.id);
            if (const json &efforts = entry.value("reasoning_efforts", json()); efforts.is_array()) {
                for (const json &level : efforts) {
                    if (level.is_string()) {
                        std::string name = level.get<std::string>();
                        model.reasoning_efforts.push_back(name == "none" ? "instant" : name);
                    }
                }
                // No levels to pick: the model runs with its own setting.
                if (model.reasoning_efforts.empty()) {
                    model.reasoning_efforts = {"auto"};
                }
            } else if (model.vendor == "codex") {
                model.reasoning_efforts = {"instant", "low", "medium", "high"};
            }
            models.push_back(std::move(model));
        }
        return models;
    }

private:
    std::vector<std::string> headers() const {
        return {"Content-Type: application/json", "Accept: text/event-stream", "Authorization: Bearer " + api_key_};
    }

    std::string base_url_;
    std::string api_key_;
    std::string default_model_;
};

}  // namespace

std::unique_ptr<Backend> harmony_gateway_backend(std::string api_key, std::string base_url, std::string model) {
    return std::make_unique<ResponsesBackend>(base_url.empty() ? "https://127.0.0.1:8787/v1" : base_url,
                                              std::move(api_key),
                                              model.empty() ? "anthropic:claude-sonnet-5" : model);
}

}  // namespace harmony
