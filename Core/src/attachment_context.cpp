// What the model sees of the files a person sends. Images go in as images.
// Text small enough to read in one go is placed in the turn itself. Larger
// text, and every other file, is named by its path under attachments/ so the
// model can page through it or search it with read_attachment.

#include <algorithm>
#include <cctype>
#include <fstream>
#include <sstream>

#include "api_internal.h"
#include "harmony/image_fit.h"
#include "harmony/tools.h"

namespace harmony {
namespace {

constexpr std::size_t inline_limit = 100 * 1024;
constexpr long long default_lines = 400;
constexpr long long max_lines = 2000;
constexpr std::size_t output_limit = 64 * 1024;
constexpr std::size_t max_matches = 200;

bool starts_with(const std::string &text, const std::string &prefix) {
    return text.rfind(prefix, 0) == 0;
}

std::string lowered(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}

bool is_image(const Attachment &attachment) { return starts_with(attachment.mime, "image/"); }

bool is_text(const Attachment &attachment) {
    std::string mime = lowered(attachment.mime);
    if (starts_with(mime, "text/")) {
        return true;
    }
    for (const char *type : {"application/json", "application/xml", "application/yaml",
                             "application/x-yaml", "application/toml", "application/javascript",
                             "application/x-sh", "application/sql"}) {
        if (starts_with(mime, type)) {
            return true;
        }
    }
    std::string name = lowered(attachment.filename);
    std::size_t dot = name.rfind('.');
    if (dot == std::string::npos) {
        return false;
    }
    std::string ext = name.substr(dot + 1);
    for (const char *known : {"txt", "md", "markdown", "csv", "tsv", "log", "json", "yaml", "yml",
                              "toml", "xml", "html", "css", "js", "ts", "tsx", "jsx", "py", "rs",
                              "swift", "c", "h", "cc", "cpp", "hpp", "java", "kt", "go", "rb",
                              "sh", "sql", "ini", "cfg", "conf"}) {
        if (ext == known) {
            return true;
        }
    }
    return false;
}

std::string raw_file(const Store &store, const std::string &id) {
    std::ifstream in(store.files_directory() + "/" + id, std::ios::binary);
    std::ostringstream bytes;
    bytes << in.rdbuf();
    return bytes.str();
}

std::string human_size(long long size) {
    if (size < 1024) {
        return std::to_string(size) + " B";
    }
    if (size < 1024 * 1024) {
        return std::to_string(size / 1024) + " KB";
    }
    std::ostringstream out;
    out.precision(1);
    out << std::fixed << static_cast<double>(size) / (1024.0 * 1024.0) << " MB";
    return out.str();
}

std::vector<std::string> split_lines(const std::string &text) {
    std::vector<std::string> lines;
    std::istringstream in(text);
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        lines.push_back(std::move(line));
    }
    return lines;
}

ToolResult result_for(const ToolCall &call, const std::string &output, bool failed) {
    ToolResult result;
    result.call_id = call.id;
    result.name = call.name;
    (failed ? result.error : result.output) = output;
    result.failed = failed;
    return result;
}

std::string clipped(std::string text) {
    if (text.size() > output_limit) {
        text.resize(output_limit);
        text += "\n[output cut at " + human_size(output_limit) + "; read a narrower range]";
    }
    return text;
}

std::string read_lines(const std::vector<std::string> &lines, long long start, long long count) {
    long long total = static_cast<long long>(lines.size());
    start = std::max(1LL, start);
    long long end = std::min(total, start + count - 1);
    std::string out = "Lines " + std::to_string(start) + "-" + std::to_string(end) + " of " +
                      std::to_string(total) + ":\n";
    for (long long index = start; index <= end; ++index) {
        out += std::to_string(index) + "\t" + lines[static_cast<std::size_t>(index - 1)] + "\n";
    }
    return out;
}

std::string search_lines(const std::vector<std::string> &lines, const std::string &pattern) {
    std::string needle = lowered(pattern);
    std::string out;
    std::size_t found = 0;
    for (std::size_t index = 0; index < lines.size(); ++index) {
        if (lowered(lines[index]).find(needle) == std::string::npos) {
            continue;
        }
        if (++found > max_matches) {
            out += "[more matches not shown]\n";
            break;
        }
        out += std::to_string(index + 1) + "\t" + lines[index] + "\n";
    }
    return found == 0 ? "No line contains \"" + pattern + "\"." : out;
}

const char *read_schema = R"({
  "type": "object",
  "properties": {
    "id": {"type": "string", "description": "The attachment id, as in attachments/<id>."},
    "start_line": {"type": "integer", "description": "First line to read, from 1. Defaults to 1."},
    "line_count": {"type": "integer", "description": "How many lines to read. Defaults to 400, at most 2000."},
    "pattern": {"type": "string", "description": "Instead of reading a range, list the lines containing this text (case-insensitive)."}
  },
  "required": ["id"]
})";

}  // namespace

Message with_attachment_contents(const ApiContext &context, Message message) {
    std::string included;
    if (!context.entitled(entitlement::vision)) {
        std::erase_if(message.attachments, [&](const Attachment &attachment) {
            if (is_image(attachment)) {
                included += "[An image, \"" + attachment.filename + "\", was attached but cannot be shown on this plan.]\n\n";
            }
            return is_image(attachment);
        });
    }
    for (Attachment &attachment : message.attachments) {
        if (is_image(attachment)) {
            if (attachment.data.empty()) {
                if (std::optional<Attachment> loaded = context.file(attachment.id, true)) {
                    attachment.data = loaded->data;
                }
            }
            attachment.data = fit_image_for_model(attachment.data, lowered(attachment.mime));
            continue;
        }
        std::string label = "\"" + attachment.filename + "\" (" + human_size(attachment.size) + ")";
        if (is_text(attachment) && static_cast<std::size_t>(attachment.size) <= inline_limit) {
            included += "<attachment name=\"" + attachment.filename + "\" path=\"attachments/" +
                        attachment.id + "\">\n" + raw_file(context.store, attachment.id) +
                        "\n</attachment>\n\n";
        } else {
            included += "[Attached " + label + " at attachments/" + attachment.id + ", " +
                        (is_text(attachment) ? "too large to include here"
                                             : "a " + attachment.mime + " file not shown here") +
                        ". Use read_attachment with id \"" + attachment.id +
                        "\" to read parts of it or search it.]\n\n";
        }
    }
    message.content = included + message.content;
    return message;
}

TurnTools with_attachment_tools(ApiContext &context, TurnTools tools) {
    tools.definitions.push_back(
        {"read_attachment",
         "Read a file the person attached, by the id in its attachments/<id> path. Answers a range "
         "of numbered lines, or with `pattern`, the lines that contain it. Use it for attachments "
         "too large to include in the conversation.",
         read_schema});
    const Store *store = &context.store;
    ApiContext *ctx = &context;
    auto next = std::move(tools.run);
    tools.run = [store, ctx, next](const ToolCall &call) -> std::optional<ToolResult> {
        if (call.name != "read_attachment") {
            return next ? next(call) : std::nullopt;
        }
        std::string id = arg_text(call.input, "id");
        if (starts_with(id, "attachments/")) {
            id = id.substr(12);
        }
        std::optional<Attachment> attachment = ctx->file(id, false);
        if (!attachment) {
            return result_for(call, "No attachment with id \"" + id + "\".", true);
        }
        if (!is_text(*attachment)) {
            return result_for(call, attachment->filename + " is a " + attachment->mime +
                                        " file, which cannot be read as text.",
                              true);
        }
        std::vector<std::string> lines = split_lines(raw_file(*store, id));
        std::string header = attachment->filename + ", " + human_size(attachment->size) + ", " +
                             std::to_string(lines.size()) + " lines.\n";
        std::string pattern = arg_text(call.input, "pattern");
        if (!pattern.empty()) {
            return result_for(call, clipped(header + search_lines(lines, pattern)), false);
        }
        long long start = arg_int(call.input, "start_line");
        long long count = arg_int(call.input, "line_count");
        count = count <= 0 ? default_lines : std::min(count, max_lines);
        return result_for(call, clipped(header + read_lines(lines, start <= 0 ? 1 : start, count)),
                          false);
    };
    return tools;
}

}  // namespace harmony
