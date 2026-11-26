#include "harmony/search.h"

#include <filesystem>

#include "harmony/cancel.h"
#include "harmony/file_tools.h"
#include "harmony_search.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

// The search runs on this thread, so the turn's stop applies to it.
int stopped(void *) {
    return turn_cancelled() ? 1 : 0;
}

}  // namespace

std::string search_files(const std::string &args) {
    json request = json::parse(args, nullptr, false);
    if (!request.is_object()) {
        return json{{"error", "The search arguments are not a JSON object."}}.dump();
    }
    std::string path = request.contains("path") && request["path"].is_string()
                           ? request["path"].get<std::string>()
                           : "";
    std::string resolved = resolve_path(path);
    std::error_code code;
    std::filesystem::path absolute = std::filesystem::absolute(resolved.empty() ? "." : resolved, code);
    request["path"] = code ? resolved : absolute.lexically_normal().string();
    std::string text = request.dump(-1, ' ', false, json::error_handler_t::replace);
    char *answer = harmony_search(text.c_str(), stopped, nullptr);
    std::string out = answer ? answer : json{{"error", "The search answered nothing."}}.dump();
    harmony_search_free(answer);
    return out;
}

}  // namespace harmony
