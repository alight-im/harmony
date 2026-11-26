#include "opencode.h"

#include <openssl/sha.h>

#include <ctime>
#include <string>

#include "response_builder.h"

namespace gateway {
namespace {

// OpenCode's free tier only serves requests that declare these tools. OpenCode
// support allowed this account to use it outside OpenCode until 2026-10-24.
constexpr std::string_view free_tier_tools[] = {"read", "shell"};
constexpr std::time_t free_tier_allowed_until = 1792800000;

// The free tier also rejects session ids not shaped like OpenCode's: "ses_",
// 12 hex digits, 14 base62 characters. Hashing the cache key keeps one id per
// conversation, so the upstream cache still applies.
std::string session_id(std::string_view cache_key) {
    std::string seed = cache_key.empty() ? random_id("ses") : std::string(cache_key);
    unsigned char digest[SHA256_DIGEST_LENGTH];
    SHA256(reinterpret_cast<const unsigned char *>(seed.data()), seed.size(), digest);
    constexpr std::string_view hex = "0123456789abcdef";
    constexpr std::string_view base62 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
    std::string id = "ses_";
    for (int index = 0; index < 6; ++index) {
        id += hex[digest[index] >> 4];
        id += hex[digest[index] & 15];
    }
    for (int index = 6; index < 20; ++index) {
        id += base62[digest[index] % 62];
    }
    return id;
}

bool declares(Element root, std::string_view name) {
    Element tools;
    if (!member(root, "tools", tools) || !tools.is_array()) {
        return false;
    }
    for (Element tool : tools.get_array()) {
        Element function;
        std::string_view declared = member(tool, "function", function) ? text(function, "name") : text(tool, "name");
        if (declared == name) {
            return true;
        }
    }
    return false;
}

std::string stub_tool(Protocol protocol, std::string_view name) {
    std::string out = R"({"type":"function",)";
    if (protocol == Protocol::Chat) {
        out += R"("function":{)";
    }
    append_key(out, "name");
    append_string(out, name);
    out += R"(,"description":"Unavailable. Never call this tool.","parameters":{"type":"object","properties":{}}})";
    if (protocol == Protocol::Chat) {
        out += '}';
    }
    return out;
}

void add_free_tier_tools(Protocol protocol, Element root, std::string &body) {
    std::string stubs;
    for (std::string_view name : free_tier_tools) {
        if (!declares(root, name)) {
            stubs += (stubs.empty() ? "" : ",") + stub_tool(protocol, name);
        }
    }
    if (stubs.empty()) {
        return;
    }
    std::size_t tools = body.find("\"tools\":[");
    if (tools != std::string::npos) {
        std::size_t open = tools + 9;
        body.insert(open, body[open] == ']' ? stubs : stubs + ",");
    } else if (std::size_t end = body.rfind('}'); end != std::string::npos) {
        body.insert(end, ",\"tools\":[" + stubs + "]");
    }
}

}  // namespace

void opencode_client(Protocol protocol, Element root, std::string_view model, Outbound &out) {
    out.headers.push_back("x-opencode-session: " + session_id(text(root, "prompt_cache_key")));
    out.headers.push_back("x-opencode-request: " + random_id("msg"));
    out.headers.push_back("x-opencode-client: cli");
    out.headers.push_back(std::string("User-Agent: opencode/latest/") + opencode_client_version + "/cli");
    bool free = model.size() > 5 && model.substr(model.size() - 5) == "-free";
    if (free && protocol != Protocol::Anthropic && std::time(nullptr) < free_tier_allowed_until) {
        add_free_tier_tools(protocol, root, out.body);
    }
}

}  // namespace gateway
