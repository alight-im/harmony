// What the gateway serves and with which credentials, read from one JSON file
// (by default ~/.harmony/gateway.json, kept 0600):
//
//   {
//     "listen": "127.0.0.1:8787",
//     "workers": 0,
//     "quic": true,
//     "tls_cert": "<optional PEM path>", "tls_key": "<optional PEM path>",
//     "tokens": ["<bearer token a client sends>"],
//     "providers": [
//       {"name": "codex", "keys": [{"id": "main", "secret": "<access token>",
//         "refresh_token": "...", "expires_at": 0, "account_id": "..."}]},
//       {"name": "anthropic", "keys": [{"id": "max", "secret": "...", "auth": "oauth"}]},
//       {"name": "openrouter", "base_url": "https://openrouter.ai/api/v1", "keys": [...]}
//     ]
//   }
//
// A provider's name picks its protocol and defaults; `base_url` overrides the
// default endpoint. Workers 0 means one per core. With `quic`, HTTP/3 is
// served on the same port over UDP; without a certificate a self-signed one
// is made next to this file.
#ifndef HARMONY_GATEWAY_CONFIG_H
#define HARMONY_GATEWAY_CONFIG_H

#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace gateway {

enum class Protocol {
    Responses,  // OpenAI Responses API, forwarded as is
    Anthropic,  // Anthropic Messages API
    Chat,       // OpenAI chat completions
};

// The Codex CLI release we present as; ChatGPT hides models from older ones.
constexpr const char *codex_client_version = "0.167.1";
constexpr const char *opencode_client_version = "2.0.15";

// How a model thinks, as its provider reports it.
struct Reasoning {
    bool known = false;
    bool adaptive = false;
    bool budget = false;
    // Thinking can't be turned off; the API rejects "disabled".
    bool always = false;
    // The effort levels it takes, lowest first.
    std::vector<std::string> efforts;
};

struct ProviderSpec {
    std::string name;
    Protocol protocol = Protocol::Chat;
    std::string base_url;
    // The ChatGPT subscription backend, which takes a narrower request.
    bool codex = false;
    // How a chat provider takes reasoning effort: "nested" as
    // `reasoning: {effort}`, "top" as `reasoning_effort`, empty for not at all.
    std::string reasoning_param;
    std::vector<std::pair<std::string, std::string>> headers;
    // Only list the provider's free models.
    bool free_only = false;
    // Models on this provider speak different APIs; models.dev says which.
    bool mixed_protocols = false;
    // Send the headers OpenCode's own client sends to its Zen and Go endpoints.
    bool opencode_client = false;
};

struct KeyConfig {
    std::string id;
    std::string secret;
    // "oauth" for a subscription token, empty for an API key.
    std::string auth;
    std::string refresh_token;
    std::int64_t expires_at = 0;  // ms since the epoch
    std::string account_id;
};

struct ProviderConfig {
    ProviderSpec spec;
    std::vector<KeyConfig> keys;
};

struct Config {
    std::string path;
    std::string host = "127.0.0.1";
    int port = 8787;
    int workers = 0;
    bool quic = true;
    std::string tls_cert;
    std::string tls_key;
    std::vector<std::string> tokens;
    std::vector<ProviderConfig> providers;
};

// The defaults for a provider the gateway knows by name.
std::optional<ProviderSpec> known_provider(const std::string &name);

std::string default_config_path();

std::optional<Config> load_config(const std::string &path, std::string &error);

// Writes the file atomically, readable only by its owner.
bool save_config(const Config &config, std::string &error);

}  // namespace gateway

#endif
