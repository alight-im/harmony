// How models are named and grouped for people. Clients show these verbatim,
// so naming fixes live here.

#include "model_names.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <map>
#include <set>
#include <sstream>
#include <vector>

namespace harmony {
namespace {

bool all_of_chars(const std::string &text, const char *allowed_extra) {
    return !text.empty() && std::all_of(text.begin(), text.end(), [&](unsigned char c) {
        return std::isdigit(c) || std::strchr(allowed_extra, c) != nullptr;
    });
}

std::string pretty_word(const std::string &token) {
    std::string low = token;
    std::transform(low.begin(), low.end(), low.begin(), [](unsigned char c) { return std::tolower(c); });
    if (low == "deepseek") return "DeepSeek";
    bool active_size = low.size() >= 3 && low[0] == 'a' && low.back() == 'b' &&
                       all_of_chars(low.substr(1, low.size() - 2), ".");
    if (low == "oss" || low == "gpt" || low == "ai" || low == "tts" || low == "it" || low == "vlm" ||
        active_size) {
        std::transform(low.begin(), low.end(), low.begin(), [](unsigned char c) { return std::toupper(c); });
        return low;
    }
    if (std::isdigit(static_cast<unsigned char>(token[0]))) {
        bool size = token.back() == 'b' && all_of_chars(token.substr(0, token.size() - 1), ".");
        return size ? token.substr(0, token.size() - 1) + "B" : token;
    }
    if (token.size() <= 3 && token[0] == 'o' && all_of_chars(token.substr(1), "")) return token;
    if (token.size() >= 2 && token[0] == 'v' && all_of_chars(token.substr(1), ".")) return "V" + token.substr(1);
    std::string out = token;
    out[0] = static_cast<char>(std::toupper(static_cast<unsigned char>(out[0])));
    return out;
}

}  // namespace

std::string pretty_model_name(const std::string &id) {
    std::size_t cut = id.find_last_of("/:");
    std::string base = cut == std::string::npos ? id : id.substr(cut + 1);
    std::vector<std::string> tokens;
    std::size_t start = 0;
    while (start <= base.size()) {
        std::size_t dash = base.find('-', start);
        std::string token = base.substr(start, dash == std::string::npos ? std::string::npos : dash - start);
        if (!token.empty() && !(token.size() == 8 && all_of_chars(token, ""))) {
            tokens.push_back(token);
        }
        if (dash == std::string::npos) break;
        start = dash + 1;
    }
    if (tokens.empty()) return id;
    std::vector<std::string> words;
    std::size_t i = 0;
    if (tokens[0] == "gpt") {
        std::string version = tokens.size() > 1 ? tokens[1] : "";
        if (std::all_of(version.begin(), version.end(), [](unsigned char c) { return std::isalpha(c); })) {
            std::transform(version.begin(), version.end(), version.begin(),
                           [](unsigned char c) { return std::toupper(c); });
        }
        words.push_back(version.empty() ? "GPT" : "GPT-" + version);
        i = std::min<std::size_t>(2, tokens.size());
    }
    bool previous_number = false;
    for (; i < tokens.size(); ++i) {
        bool number = tokens[i].size() <= 2 && all_of_chars(tokens[i], "");
        if (number && previous_number) {
            words.back() += "." + tokens[i];
        } else {
            words.push_back(pretty_word(tokens[i]));
        }
        previous_number = number;
    }
    std::string out;
    for (const std::string &word : words) {
        out += (out.empty() ? "" : " ") + word;
    }
    return out;
}

static std::string maker_group(const std::string &vendor, const std::string &id) {
    static const std::map<std::string, std::string> labels = {
        {"anthropic", "Anthropic"}, {"openai", "OpenAI"},       {"codex", "OpenAI"},
        {"google", "Google"},       {"gemini", "Google"},       {"deepseek", "DeepSeek"},
        {"deepseek-ai", "DeepSeek"}, {"meta", "Meta"},          {"meta-llama", "Meta"},
        {"mistralai", "Mistral"},   {"mistral", "Mistral"},     {"mistral-ai", "Mistral"},
        {"nv-mistralai", "Mistral"}, {"nvidia", "NVIDIA"},      {"qwen", "Qwen"},
        {"moonshotai", "Kimi"},     {"z-ai", "Zhipu"},    {"z.ai", "Zhipu"},
        {"zhipu", "Zhipu"},   {"x-ai", "xAI"},            {"xai", "xAI"},
        {"minimax", "MiniMax"},     {"01-ai", "01.AI (Yi)"},    {"baai", "BAAI"},
        {"snowflake", "Snowflake"}, {"abacusai", "Abacus.AI"},  {"microsoft", "Microsoft"},
        {"opencode", "OpenCode"},  {"openrouter", "OpenRouter"}, {"groq", "Groq"},
    };
    static const std::vector<std::pair<const char *, const char *>> families = {
        {"claude", "Anthropic"}, {"gpt", "OpenAI"},        {"nemotron", "NVIDIA"},
        {"deepseek", "DeepSeek"}, {"llama", "Meta"},       {"qwen", "Qwen"},
        {"mistral", "Mistral"},  {"mixtral", "Mistral"},   {"ministral", "Mistral"},
        {"codestral", "Mistral"}, {"kimi", "Kimi"},        {"glm", "Zhipu"},
        {"phi", "Microsoft"},    {"gemma", "Google"},      {"gemini", "Google"},
        {"grok", "xAI"},         {"minimax", "MiniMax"},
    };
    auto lower = [](std::string text) {
        std::transform(text.begin(), text.end(), text.begin(),
                       [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        if (!text.empty() && text[0] == '~') {
            text.erase(0, 1);
        }
        return text;
    };
    std::string low_id = lower(id);
    std::size_t colon = low_id.find(':');
    std::string bare = colon == std::string::npos ? low_id : low_id.substr(colon + 1);
    // A "maker/model" id names its maker; hosts like NVIDIA serve other makers' models.
    std::size_t slash = bare.find('/');
    if (slash != std::string::npos) {
        if (auto found = labels.find(lower(bare.substr(0, slash))); found != labels.end()) {
            return found->second;
        }
    }
    if (auto found = labels.find(lower(vendor)); slash == std::string::npos && found != labels.end()) {
        return found->second;
    }
    for (const auto &[token, label] : families) {
        if (bare.find(token) != std::string::npos) {
            return label;
        }
    }
    // A vendor that arrived as a label, like OpenRouter's "Upstage", is shown as is.
    bool labelled = std::any_of(vendor.begin(), vendor.end(), [](unsigned char c) { return std::isupper(c); });
    return labelled ? vendor : "Other";
}

// Anthropic, OpenAI and Google serve their own models. Their open weights run
// by another host, like gpt-oss on Groq, belong to that host.
std::string model_group(const std::string &vendor, const std::string &id) {
    std::string group = maker_group(vendor, id);
    if (group != "Anthropic" && group != "OpenAI" && group != "Google") {
        return group;
    }
    std::string host = vendor;
    std::transform(host.begin(), host.end(), host.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    bool own = host == "anthropic" || host == "openai" || host == "codex" || host == "google" || host == "gemini";
    if (own && id.find("gpt-oss") == std::string::npos) {
        return group;
    }
    std::string hosted = maker_group(host, "");
    return hosted == group ? "Other" : hosted;
}

bool chat_capable(const std::string &id) {
    std::string low = id;
    std::transform(low.begin(), low.end(), low.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    for (const char *marker : {"tts", "embed", "transcribe", "whisper", "lyria", "veo-", "imagen",
                               "-image", "image-", "robotics", "reward", "rerank", "retriever",
                               "nemoguard", "safety", "moderation", "clip", "realtime", "audio",
                               "orpheus", "playai", "speech", "detector", "calibration",
                               "cosmos", "parse", "guard"}) {
        if (low.find(marker) != std::string::npos) {
            return false;
        }
    }
    return true;
}

bool listed_group(const std::string &group) {
    static const std::set<std::string> groups = {"Anthropic", "Google",  "OpenAI",      "Kimi",
                                                 "OpenCode",  "NVIDIA",  "Zhipu",
                                                 "Qwen",      "DeepSeek", "Poolside"};
    return groups.count(group) > 0;
}

namespace {

struct Line {
    std::string key;
    std::vector<int> version;
};

std::vector<int> parse_version(const std::string &text) {
    std::vector<int> parts;
    std::size_t start = 0;
    while (start < text.size()) {
        std::size_t dot = text.find('.', start);
        std::string part = text.substr(start, dot == std::string::npos ? std::string::npos : dot - start);
        if (part.empty() || !all_of_chars(part, "")) {
            return {};
        }
        parts.push_back(std::stoi(part));
        if (dot == std::string::npos) break;
        start = dot + 1;
    }
    return parts;
}

bool is_size(const std::string &word) {
    // "70b", "a3b", "2.4t", "8k", "(8b)".
    std::string core = word;
    if (!core.empty() && core[0] == 'a') core = core.substr(1);
    if (core.empty() || !std::isdigit(static_cast<unsigned char>(core[0]))) return false;
    char unit = core.back();
    return (unit == 'b' || unit == 't' || unit == 'k' || unit == 'm') &&
           all_of_chars(core.substr(0, core.size() - 1), ".");
}

// "GPT-5.6 Sol" is line "gpt sol" at 5.6, "Qwen3.6 Plus" line "qwen plus" at 3.6.
Line model_line(const std::string &name) {
    static const std::set<std::string> noise = {"preview", "exp", "experimental", "instruct", "it"};
    Line line;
    std::string token;
    auto take = [&](std::string word) {
        std::transform(word.begin(), word.end(), word.begin(),
                       [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        if (word.size() > 2 && word.front() == '(' && word.back() == ')' && word != "(free)") {
            return;
        }
        if (word.empty() || is_size(word) || noise.count(word)) return;
        if (line.version.empty()) {
            std::size_t digit = word.find_first_of("0123456789");
            std::size_t end = digit == std::string::npos ? digit : word.find_first_not_of("0123456789.", digit);
            std::string number = digit == std::string::npos ? "" : word.substr(digit, end - digit);
            if (std::vector<int> version = parse_version(number);
                !version.empty() && version[0] < 100 && digit <= 4) {
                line.version = version;
                word = word.substr(0, digit) + (end == std::string::npos ? "" : word.substr(end));
            }
        } else if (!parse_version(word).empty()) {
            return;
        }
        if (!word.empty()) {
            line.key += (line.key.empty() ? "" : " ") + word;
        }
    };
    for (char c : name + " ") {
        if (c == ' ' || c == '-') {
            take(token);
            token.clear();
        } else {
            token += c;
        }
    }
    return line;
}

// Tiers that keep their own release cadence, so an older number is still current.
bool tier_line(const std::string &key) {
    static const std::set<std::string> tiers = {"pro", "haiku", "sonnet", "opus", "fable", "flash", "lite"};
    std::istringstream words(key);
    std::string word;
    while (words >> word) {
        if (tiers.count(word)) return true;
    }
    return false;
}

double as_number(const std::vector<int> &version) {
    double value = version.empty() ? 0 : version[0];
    if (version.size() > 1) {
        value += version[1] / (version[1] >= 10 ? 100.0 : 10.0);
    }
    return value;
}

}  // namespace

std::vector<bool> newest_of_each_line(const std::vector<std::string> &names) {
    // Retired lines and variants nobody should pick over the current model.
    static const std::vector<std::string> stale = {
        "latest", "(batch)", "custom tools", "customtools", "gpt-4", "openai o1", "openai o3", "openai o4", "codellama",
        "codegemma", "recurrentgemma", "diffusiongemma", "deplot", "vila", "neva", "riva", "llama2",
        "chatqa", "minitron", "deepseek coder", "deepseek r1", "hermes", "aion", "gemma 2b", "antigravity",
        "deep research", "nano banana", "llama 3", "nemotron 4", "qwen qwen plus", "qwen qwen-plus"};
    auto family_of = [](const std::string &key) { return key.substr(0, key.find(' ', key.find(' ') + 1)); };
    std::vector<Line> lines;
    std::vector<bool> retired;
    std::map<std::string, std::vector<int>> best;
    std::map<std::string, double> family_best;
    for (const std::string &name : names) {
        std::string low = name;
        std::transform(low.begin(), low.end(), low.begin(),
                       [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        retired.push_back(std::any_of(stale.begin(), stale.end(),
                                      [&](const std::string &word) { return low.find(word) != std::string::npos; }));
        lines.push_back(model_line(name));
        if (retired.back()) continue;
        const Line &line = lines.back();
        best[line.key] = std::max(best[line.key], line.version);
        // The family is the vendor group and the model's first word: "anthropic claude".
        double &top = family_best[family_of(line.key)];
        top = std::max(top, as_number(line.version));
    }
    std::set<std::string> seen;
    std::vector<bool> keep;
    for (std::size_t i = 0; i < names.size(); ++i) {
        const Line &line = lines[i];
        std::string version_key = line.key;
        for (int part : line.version) version_key += "." + std::to_string(part);
        bool recent = as_number(line.version) >= family_best[family_of(line.key)] - 0.5;
        // OpenAI keeps selling the previous GPT generation beside the new one,
        // so its whole recent generation stays, not only each line's newest.
        bool current = line.version.empty() ||
                       (line.version == best[line.key] && (recent || tier_line(line.key))) ||
                       (recent && line.key.starts_with("openai gpt"));
        keep.push_back(!retired[i] && current && seen.insert(version_key).second);
    }
    return keep;
}

}  // namespace harmony
