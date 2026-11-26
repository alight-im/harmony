#include "config.h"

#include <sys/stat.h>

#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>

#include "json.h"

namespace gateway {

std::optional<ProviderSpec> known_provider(const std::string &name) {
    ProviderSpec spec;
    spec.name = name;
    if (name == "codex") {
        spec.protocol = Protocol::Responses;
        spec.base_url = "https://chatgpt.com/backend-api/codex";
        spec.codex = true;
    } else if (name == "openai") {
        spec.protocol = Protocol::Responses;
        spec.base_url = "https://api.openai.com/v1";
    } else if (name == "anthropic") {
        spec.protocol = Protocol::Anthropic;
        spec.base_url = "https://api.anthropic.com";
    } else if (name == "openrouter") {
        spec.base_url = "https://openrouter.ai/api/v1";
        spec.reasoning_param = "nested";
        spec.headers = {{"HTTP-Referer", "https://harmony.local"}, {"X-Title", "Harmony"}};
    } else if (name == "opencode") {
        spec.base_url = "https://opencode.ai/zen/v1";
        spec.reasoning_param = "top";
        spec.free_only = true;
        spec.mixed_protocols = true;
        spec.opencode_client = true;
    } else if (name == "opencode-go") {
        spec.base_url = "https://opencode.ai/zen/go/v1";
        spec.reasoning_param = "top";
        spec.mixed_protocols = true;
        spec.opencode_client = true;
    } else if (name == "google") {
        spec.base_url = "https://generativelanguage.googleapis.com/v1beta/openai";
        spec.reasoning_param = "top";
    } else if (name == "vercel") {
        spec.base_url = "https://ai-gateway.vercel.sh/v1";
        spec.reasoning_param = "top";
    } else if (name == "groq") {
        spec.base_url = "https://api.groq.com/openai/v1";
    } else if (name == "nvidia") {
        spec.base_url = "https://integrate.api.nvidia.com/v1";
    } else if (name == "zhipu") {
        spec.base_url = "https://open.bigmodel.cn/api/paas/v4";
    } else {
        return std::nullopt;
    }
    return spec;
}

std::string default_config_path() {
    if (const char *path = std::getenv("HARMONY_GATEWAY_CONFIG"); path && *path) {
        return path;
    }
    const char *home = std::getenv("HOME");
    return std::string(home ? home : ".") + "/.harmony/gateway.json";
}

std::optional<Config> load_config(const std::string &path, std::string &error) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        error = "cannot read " + path;
        return std::nullopt;
    }
    std::ostringstream bytes;
    bytes << in.rdbuf();
    std::string contents = bytes.str();

    simdjson::dom::parser parser;
    Element root;
    if (parser.parse(contents).get(root) != simdjson::SUCCESS || !root.is_object()) {
        error = path + " is not a JSON object";
        return std::nullopt;
    }
    Config config;
    config.path = path;
    std::string listen(text(root, "listen", "127.0.0.1:8787"));
    std::size_t colon = listen.rfind(':');
    if (colon != std::string::npos) {
        config.host = listen.substr(0, colon);
        config.port = std::atoi(listen.c_str() + colon + 1);
    }
    config.workers = static_cast<int>(integer(root, "workers", 0));
    config.quic = boolean(root, "quic", true);
    std::string directory = path.substr(0, path.rfind('/') == std::string::npos ? 0 : path.rfind('/') + 1);
    config.tls_cert = std::string(text(root, "tls_cert"));
    config.tls_key = std::string(text(root, "tls_key"));
    if (config.tls_cert.empty() || config.tls_key.empty()) {
        config.tls_cert = directory + "gateway-cert.pem";
        config.tls_key = directory + "gateway-key.pem";
    }

    Element list;
    if (member(root, "tokens", list) && list.is_array()) {
        for (Element token : list.get_array()) {
            std::string_view value;
            if (token.get(value) == simdjson::SUCCESS && !value.empty()) {
                config.tokens.emplace_back(value);
            }
        }
    }
    if (member(root, "providers", list) && list.is_array()) {
        for (Element entry : list.get_array()) {
            std::string name(text(entry, "name"));
            std::optional<ProviderSpec> spec = known_provider(name);
            if (!spec) {
                std::fprintf(stderr, "harmony-gateway: unknown provider \"%s\" skipped\n",
                             name.c_str());
                continue;
            }
            ProviderConfig provider;
            provider.spec = *spec;
            if (std::string_view base = text(entry, "base_url"); !base.empty()) {
                provider.spec.base_url = std::string(base);
            }
            while (!provider.spec.base_url.empty() && provider.spec.base_url.back() == '/') {
                provider.spec.base_url.pop_back();
            }
            Element keys;
            if (member(entry, "keys", keys) && keys.is_array()) {
                for (Element item : keys.get_array()) {
                    KeyConfig key;
                    key.id = std::string(text(item, "id"));
                    key.secret = std::string(text(item, "secret"));
                    key.auth = std::string(text(item, "auth"));
                    key.refresh_token = std::string(text(item, "refresh_token"));
                    key.expires_at = integer(item, "expires_at", 0);
                    key.account_id = std::string(text(item, "account_id"));
                    if (key.secret.empty()) {
                        continue;
                    }
                    if (key.id.empty()) {
                        key.id = name + "-" + std::to_string(provider.keys.size() + 1);
                    }
                    provider.keys.push_back(std::move(key));
                }
            }
            config.providers.push_back(std::move(provider));
        }
    }
    return config;
}

bool save_config(const Config &config, std::string &error) {
    std::string out = "{\n  \"listen\": ";
    append_string(out, config.host + ":" + std::to_string(config.port));
    out += ",\n  \"workers\": " + std::to_string(config.workers);
    out += config.quic ? ",\n  \"quic\": true" : ",\n  \"quic\": false";
    out += ",\n  \"tls_cert\": ";
    append_string(out, config.tls_cert);
    out += ",\n  \"tls_key\": ";
    append_string(out, config.tls_key);
    out += ",\n  \"tokens\": [";
    for (std::size_t index = 0; index < config.tokens.size(); ++index) {
        out += index ? ", " : "";
        append_string(out, config.tokens[index]);
    }
    out += "],\n  \"providers\": [";
    for (std::size_t index = 0; index < config.providers.size(); ++index) {
        const ProviderConfig &provider = config.providers[index];
        out += index ? ",\n    {" : "\n    {";
        append_key(out, "name");
        append_string(out, provider.spec.name);
        std::optional<ProviderSpec> spec = known_provider(provider.spec.name);
        if (spec && spec->base_url != provider.spec.base_url) {
            out += ", ";
            append_key(out, "base_url");
            append_string(out, provider.spec.base_url);
        }
        out += ", \"keys\": [";
        for (std::size_t k = 0; k < provider.keys.size(); ++k) {
            const KeyConfig &key = provider.keys[k];
            out += k ? ",\n      {" : "\n      {";
            append_key(out, "id");
            append_string(out, key.id);
            out += ", ";
            append_key(out, "secret");
            append_string(out, key.secret);
            if (!key.auth.empty()) {
                out += ", ";
                append_key(out, "auth");
                append_string(out, key.auth);
            }
            if (!key.refresh_token.empty()) {
                out += ", ";
                append_key(out, "refresh_token");
                append_string(out, key.refresh_token);
            }
            if (key.expires_at) {
                out += ", \"expires_at\": " + std::to_string(key.expires_at);
            }
            if (!key.account_id.empty()) {
                out += ", ";
                append_key(out, "account_id");
                append_string(out, key.account_id);
            }
            out += "}";
        }
        out += provider.keys.empty() ? "]}" : "\n    ]}";
    }
    out += "\n  ]\n}\n";

    std::string temporary = config.path + ".tmp";
    {
        std::ofstream file(temporary, std::ios::binary | std::ios::trunc);
        if (!file) {
            error = "cannot write " + temporary;
            return false;
        }
        file << out;
        if (!file) {
            error = "cannot write " + temporary;
            return false;
        }
    }
    ::chmod(temporary.c_str(), 0600);
    if (std::rename(temporary.c_str(), config.path.c_str()) != 0) {
        error = "cannot replace " + config.path;
        return false;
    }
    return true;
}

}  // namespace gateway
