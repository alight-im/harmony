// Vendor icons for the model picker. The catalog names an icon per vendor
// group; this serves it from a disk cache, fetching it once from LobeHub's
// static icon set. Clients cache by URL, so bumping `icon_version` makes every
// client refetch.

#include <cctype>
#include <fstream>
#include <map>
#include <mutex>
#include <sstream>
#include <sys/stat.h>

#include "api_internal.h"
#include "gateway_http.h"

namespace harmony {
namespace {

const char *icon_version = "1";
const char *icon_source = "https://unpkg.com/@lobehub/icons-static-png@1.97.1/";

std::string icon_slug(const std::string &group) {
    static const std::map<std::string, std::string> slugs = {
        {"Anthropic", "claude-color"},    {"OpenAI", "openai"},           {"Google", "gemini-color"},
        {"DeepSeek", "deepseek-color"},   {"Meta", "meta-color"},         {"Mistral", "mistral-color"},
        {"NVIDIA", "nvidia-color"},       {"Qwen", "qwen-color"},         {"Kimi", "kimi-color"},
        {"Zhipu", "zhipu-color"},   {"xAI", "xai"},                {"MiniMax", "minimax-color"},
        {"Microsoft", "microsoft-color"}, {"01.AI (Yi)", "yi-color"},     {"OpenCode", "opencode"},
        {"Cohere", "cohere-color"},       {"Perplexity", "perplexity-color"},
        {"Amazon", "aws-color"},          {"ByteDance Seed", "bytedance-color"},
        {"Baidu", "baidu-color"},         {"Tencent", "hunyuan-color"},   {"Xiaomi", "xiaomimimo"},
        {"AI21", "ai21"},                 {"Inception", "inception"},     {"Liquid", "liquid"},
        {"IBM", "ibm"},                   {"Upstage", "upstage-color"},   {"StepFun", "stepfun-color"},
        {"Z.ai", "zhipu-color"},          {"MoonshotAI", "kimi-color"},   {"Nous", "nousresearch"},
        {"Arcee AI", "arcee-color"},      {"LiquidAI", "liquid"},         {"Sakana", "sakana"},
        {"Meituan", "longcat-color"},     {"Kwaipilot", "kwaipilot-color"}, {"AionLabs", "aionlabs"},
        {"OpenRouter", "openrouter"},     {"ByteDance", "bytedance-color"}, {"Poolside", "poolside"},
        {"Relace", "relace"},             {"Morph", "morph"},             {"SpaceXAI", "xai"},
    };
    if (auto found = slugs.find(group); found != slugs.end()) {
        return found->second;
    }
    return "";
}

bool valid_slug(const std::string &slug) {
    if (slug.empty() || slug.size() > 64) {
        return false;
    }
    for (unsigned char c : slug) {
        if (!std::isalnum(c) && c != '-') {
            return false;
        }
    }
    return true;
}

std::mutex icon_mutex;
std::map<std::string, std::string> icon_memory;

// The PNG for `slug` in `theme`, from memory, then disk, then the network.
std::string icon_bytes(const std::string &directory, const std::string &slug, const std::string &theme) {
    std::string key = theme + "/" + slug;
    std::lock_guard<std::mutex> lock(icon_mutex);
    if (auto found = icon_memory.find(key); found != icon_memory.end()) {
        return found->second;
    }
    std::string path = directory + "/" + theme + "-" + slug + ".png";
    std::ifstream cached(path, std::ios::binary);
    if (cached) {
        std::stringstream buffer;
        buffer << cached.rdbuf();
        return icon_memory[key] = buffer.str();
    }
    HttpResult result = http_get(icon_source + theme + "/" + slug + ".png", {}, 15);
    bool png = result.status == 200 && result.body.size() > 8 && result.body.compare(1, 3, "PNG") == 0;
    if (!png) {
        return "";
    }
    ::mkdir(directory.c_str(), 0755);
    std::ofstream(path, std::ios::binary) << result.body;
    return icon_memory[key] = result.body;
}

}  // namespace

json group_icon_json(const std::string &group) {
    std::string slug = icon_slug(group);
    if (slug.empty()) {
        return nullptr;
    }
    std::string base = "/api/harmony/icons/" + slug + "?v=" + icon_version + "&theme=";
    return {{"light", base + "light"}, {"dark", base + "dark"}};
}

std::optional<HttpResponse> handle_icon_routes(ApiContext &context, const HttpRequest &request,
                                               const std::vector<std::string> &parts) {
    if (parts.size() != 4 || parts[1] != "harmony" || parts[2] != "icons" || request.method != "GET") {
        return std::nullopt;
    }
    const std::string &slug = parts[3];
    std::string theme = request.param("theme") == "dark" ? "dark" : "light";
    if (!valid_slug(slug)) {
        return error_response(400, "bad_request", "Unknown icon.");
    }
    std::string bytes = icon_bytes(context.store.files_directory() + "/../icons", slug, theme);
    if (bytes.empty()) {
        return error_response(404, "not_found", "No such icon.");
    }
    HttpResponse response;
    response.content_type = "image/png";
    response.body = std::move(bytes);
    return response;
}

}  // namespace harmony
