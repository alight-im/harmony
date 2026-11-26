#include <cstdlib>
#include <string>

#include "api_internal.h"
#include "gateway_http.h"
#include "harmony/tools.h"

namespace harmony {
namespace {

constexpr const char *parallel_base = "https://api.parallel.ai/v1";
constexpr int search_chars = 25000;
constexpr int fetch_chars = 40000;

const char *search_schema = R"({
  "type": "object",
  "properties": {
    "objective": {"type": "string", "description": "What you want to find out, in one self-contained sentence naming the key entity or topic."},
    "search_queries": {"type": "array", "items": {"type": "string"}, "minItems": 3, "maxItems": 3,
      "description": "Exactly 3 keyword queries of 3-6 words, each naming the key entity or topic. Vary names, synonyms and angles. No sentences and no site: operators."},
    "mode": {"type": "string", "enum": ["basic", "advanced"],
      "description": "basic is fast and fits everyday questions; advanced searches deeper when the answer matters more than speed. Defaults to basic."}
  },
  "required": ["objective", "search_queries"]
})";

const char *fetch_schema = R"({
  "type": "object",
  "properties": {
    "urls": {"type": "array", "items": {"type": "string"}, "minItems": 1, "maxItems": 10,
      "description": "The pages to read, as http or https URLs."},
    "objective": {"type": "string", "description": "What you are looking for on these pages. With it, only the relevant parts come back."},
    "full_content": {"type": "boolean", "description": "Return each page in full, as markdown, instead of the parts relevant to the objective."}
  },
  "required": ["urls"]
})";

ToolResult web_result(const ToolCall &call, const std::string &output, bool failed) {
    ToolResult result;
    result.call_id = call.id;
    result.name = call.name;
    (failed ? result.error : result.output) = output;
    result.failed = failed;
    return result;
}

// Parallel's results as the model reads them: numbered sources with their
// title, address, date and the text found.
std::string sources_text(const json &results, bool full) {
    std::string out;
    int index = 0;
    for (const json &entry : results) {
        if (!entry.is_object()) {
            continue;
        }
        std::string title = entry.contains("title") && entry["title"].is_string() ? entry["title"].get<std::string>() : "";
        std::string url = entry.contains("url") && entry["url"].is_string() ? entry["url"].get<std::string>() : "";
        out += "[" + std::to_string(++index) + "] " + (title.empty() ? url : title) + "\n" + url;
        if (entry.contains("publish_date") && entry["publish_date"].is_string()) {
            out += " (" + entry["publish_date"].get<std::string>() + ")";
        }
        out += "\n";
        if (full && entry.contains("full_content") && entry["full_content"].is_string()) {
            out += entry["full_content"].get<std::string>() + "\n";
        } else if (entry.contains("excerpts") && entry["excerpts"].is_array()) {
            for (const json &excerpt : entry["excerpts"]) {
                if (excerpt.is_string()) {
                    out += excerpt.get<std::string>() + "\n";
                }
            }
        }
        out += "\n";
    }
    return out;
}

std::optional<ToolResult> call_parallel(const ToolCall &call, const std::string &key, const std::string &path,
                                        const json &body, bool full) {
    HttpResult result = http_post(std::string(parallel_base) + path,
                                  {"Content-Type: application/json", "x-api-key: " + key}, body.dump(), 60);
    if (!result.reached || result.status != 200) {
        AIError error = http_error(result);
        return web_result(call, "The web request failed: " + error.detail, true);
    }
    json parsed = json::parse(result.body, nullptr, false);
    if (parsed.is_discarded() || !parsed.contains("results") || !parsed["results"].is_array()) {
        return web_result(call, "The web request returned something unreadable.", true);
    }
    std::string text = sources_text(parsed["results"], full);
    if (parsed.contains("errors") && parsed["errors"].is_array()) {
        for (const json &error : parsed["errors"]) {
            if (error.is_object() && error.contains("url") && error["url"].is_string()) {
                text += "Could not read " + error["url"].get<std::string>() + "\n";
            }
        }
    }
    return web_result(call, text.empty() ? "Nothing found." : text, false);
}

json string_list(const std::string &input, const std::string &name) {
    json args = json::parse(input, nullptr, false);
    json out = json::array();
    if (!args.is_discarded() && args.is_object() && args.contains(name) && args[name].is_array()) {
        for (const json &item : args[name]) {
            if (item.is_string() && !item.get<std::string>().empty()) {
                out.push_back(item);
            }
        }
    }
    return out;
}

}  // namespace

TurnTools with_web_tools(TurnTools tools, const std::string &model) {
    const char *key_env = std::getenv("PARALLEL_API_KEY");
    if (!key_env || !*key_env) {
        return tools;
    }
    std::string key = key_env;
    tools.definitions.push_back(
        {"web_search",
         "Search the web for current or factual information. Returns numbered sources with their "
         "title, URL, date and the passages that answer the objective. Put what you use in your "
         "own words, and link each source you rely on once, as a markdown link on the claim it "
         "supports.",
         search_schema});
    tools.definitions.push_back(
        {"web_fetch",
         "Read web pages by URL, such as search results worth a closer look or links the person "
         "gave. Returns the parts relevant to the objective, or whole pages as markdown.",
         fetch_schema});
    auto next = std::move(tools.run);
    tools.run = [key, model, next](const ToolCall &call) -> std::optional<ToolResult> {
        if (call.name == "web_search") {
            json queries = string_list(call.input, "search_queries");
            std::string objective = arg_text(call.input, "objective");
            if (queries.empty() && objective.empty()) {
                return web_result(call, "Give an objective and search_queries.", true);
            }
            if (queries.empty()) {
                queries.push_back(objective);
            }
            std::string mode = arg_text(call.input, "mode");
            json body = {{"search_queries", queries},
                         {"mode", mode == "advanced" ? "advanced" : "basic"},
                         {"max_chars_total", search_chars},
                         {"client_model", model}};
            if (!objective.empty()) {
                body["objective"] = objective;
            }
            return call_parallel(call, key, "/search", body, false);
        }
        if (call.name == "web_fetch") {
            json urls = string_list(call.input, "urls");
            if (urls.empty()) {
                return web_result(call, "Give at least one URL.", true);
            }
            std::string objective = arg_text(call.input, "objective");
            json args = json::parse(call.input, nullptr, false);
            bool full = objective.empty() || (!args.is_discarded() && args.is_object() &&
                                               args.value("full_content", false));
            json body = {{"urls", urls},
                         {"max_chars_total", fetch_chars},
                         {"client_model", model},
                         {"advanced_settings", {{"full_content", full}}}};
            if (!objective.empty()) {
                body["objective"] = objective;
            }
            return call_parallel(call, key, "/extract", body, full);
        }
        return next ? next(call) : std::nullopt;
    };
    return tools;
}

}  // namespace harmony
