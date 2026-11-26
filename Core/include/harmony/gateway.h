#ifndef HARMONY_GATEWAY_H
#define HARMONY_GATEWAY_H

// The one seam between the harness and a model. Everything the agent does with a
// model crosses this; nothing above it names a provider or a socket. Ported from
// the AI library's `Gateway` / `Request` / `Response`. Three backends: OpenRouter
// and OpenAI over the chat-completions API, and Anthropic over its Messages API.
// Every backend streams; a caller that passes no `StreamEvents` gets the whole
// answer at the end.

#include <functional>
#include <memory>
#include <string>
#include <vector>

#include "harmony/auth.h"
#include "harmony/message.h"

namespace harmony {

// A tool offered to the model: a name, a description, and a JSON Schema for its
// arguments (as a JSON string).
struct ToolDef {
    std::string name;
    std::string description;
    std::string parameters;  // JSON Schema object
    // A Lark grammar makes it a freeform tool: on the Responses API the model
    // writes raw text that matches it (a "custom" tool, as Codex offers
    // apply_patch). The call reaches the tool as {"input": text}, and backends
    // without freeform tools offer `parameters`, a single `input` string.
    std::string grammar = {};
    // The description the Responses API gets for the freeform tool; the
    // function form, sent elsewhere, uses `description`.
    std::string freeform_description = {};
};

struct Request {
    // The backend to use ("openrouter", "openai", "anthropic"). Empty lets the
    // gateway pick from the model's name.
    std::string provider;
    std::string model;
    std::vector<Message> messages;
    std::vector<ToolDef> tools;
    // "instant", "low", "medium", "high", or empty for the model's default.
    std::string reasoning;
    int max_tokens = 0;
};

// What a streaming request reports as it goes. Every member may be empty.
struct StreamEvents {
    std::function<void(const std::string &text)> text;
    std::function<void(const std::string &text)> reasoning;
    // Polled between chunks; answering true stops the request, which then
    // answers with what arrived so far and `cancelled` set.
    std::function<bool()> cancelled;
};

// One model a backend offers, for a picker.
struct ModelInfo {
    std::string id;
    std::string display_name;
    std::string vendor;
    std::vector<std::string> reasoning_efforts;
};

// Why a request produced no answer, for a person (from Agent.kira aiErrorText).
struct AIError {
    enum class Kind {
        NoRoute,
        Transport,
        Status,
        ServiceError,
        Malformed,
    } kind = Kind::ServiceError;
    std::string detail;
    long status = 0;
    // The service's own error code when it gave one, like the Harmony
    // gateway's "provider_auth" for a provider that refused its sign-in.
    std::string code = {};
};

std::string ai_error_text(const AIError &error);
// Whether the same request could succeed if sent again shortly: an overloaded
// or rate-limited provider, a server error, or a connection that broke.
// Refusals, bad requests and expired sign-ins would fail the same way again.
bool ai_error_transient(const AIError &error);
// What a person is told: never the provider's own words, which can name
// keys, credits or accounts behind the service.
std::string ai_error_message(const AIError &error);

// Tokens one request used. `input` leaves out what was read from the cache.
struct Usage {
    long long input = 0;
    long long output = 0;
    long long cache_read = 0;
    long long cache_write = 0;
    bool empty() const { return input + output + cache_read + cache_write == 0; }
};

struct Response {
    std::vector<Output> outputs;
    Usage usage;
    // The model that actually served the response (may differ from the
    // requested model when the provider falls back).
    std::string model;
};

struct GenerateResult {
    bool ok = false;
    Response response;
    AIError error;
    bool cancelled = false;
};

// One provider the gateway can route to.
class Backend {
public:
    virtual ~Backend() = default;
    virtual std::string name() const = 0;
    // A name for a person: "OpenRouter".
    virtual std::string title() const = 0;
    virtual GenerateResult generate(const Request &request, const StreamEvents *events) const = 0;
    // The models the provider offers right now. Empty when it cannot be asked.
    virtual std::vector<ModelInfo> fetch_models() const = 0;
    // The model it answers with when asked for none.
    virtual std::string default_model() const = 0;
};

// The gateway over whichever backends the keys allow. The first added is the
// default route.
class Gateway {
public:
    void add(std::unique_ptr<Backend> backend);
    bool empty() const { return backends_.empty(); }
    GenerateResult generate(const Request &request, const StreamEvents *events = nullptr) const;
    // The backend a request would go to, or null.
    const Backend *route(const Request &request) const;
    const Backend *backend(const std::string &name) const;
    const std::vector<std::unique_ptr<Backend>> &backends() const { return backends_; }
    // The default provider and model, for a request that names neither.
    std::string default_provider() const;
    std::string default_model() const;
    // `model` when some backend here can serve it, else the default model.
    std::string usable_model(const std::string &model) const;

private:
    std::vector<std::unique_ptr<Backend>> backends_;
};

// Builds a gateway from the keys present: OpenRouter, then Anthropic, then
// OpenAI, each only when its key is set. No key at all makes an empty gateway
// whose every request answers `NoRoute`.
Gateway build_gateway(const AuthKeys &keys);

// An empty `base_url` or `model` means the provider's own.
std::unique_ptr<Backend> open_router_backend(std::string api_key, std::string base_url = "",
                                             std::string model = "");
std::unique_ptr<Backend> harmony_gateway_backend(std::string api_key, std::string base_url = "",
                                                std::string model = "");
std::unique_ptr<Backend> openai_backend(std::string api_key, std::string base_url = "",
                                        std::string model = "");
std::unique_ptr<Backend> anthropic_backend(std::string api_key, std::string base_url = "",
                                           std::string model = "");

}  // namespace harmony

#endif
