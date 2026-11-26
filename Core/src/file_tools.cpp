#include "harmony/file_tools.h"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <regex>

#include "harmony/apply_patch.h"
#include "harmony/paths.h"
#include "harmony/search.h"
#include "harmony/tools.h"
#include "harmony/tunnel.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

constexpr long long default_read_lines = 2000;
constexpr std::size_t max_line_length = 2000;
constexpr std::size_t max_read_bytes = 256 * 1024;

const char *grep_description = R"(A powerful search tool built on ripgrep

Usage:
- Prefer this tool for search tasks. It searches the computer the turn works on.
- If this tool is unavailable on that computer or returns an error, use the command tool for a read-only shell fallback such as `rg` or `grep`. Do not use the shell for search when this tool works.
- Supports full regex syntax (e.g., "log.*Error", "function\s+\w+")
- Filter files with glob parameter (e.g., "*.js", "**/*.tsx") or type parameter (e.g., "js", "py", "rust")
- Output modes: "content" shows matching lines, "files_with_matches" shows only file paths (default), "count" shows match counts
- Use spawn_agent with the search agent for open-ended searches requiring multiple rounds
- Pattern syntax: Uses ripgrep (not grep) - literal braces need escaping (use `interface\{\}` to find `interface{}` in Go code)
- Multiline matching: By default patterns match within single lines only. For cross-line patterns like `struct \{[\s\S]*?field`, use `multiline: true`
- Respects .gitignore, .ignore and .rgignore, searches hidden files, and skips .git and binary files
)";

const char *apply_patch_description = R"(Use the `apply_patch` tool to edit files.
Your patch language is a stripped‑down, file‑oriented diff format designed to be easy to parse and safe to apply. You can think of it as a high‑level envelope:

*** Begin Patch
[ one or more file sections ]
*** End Patch

Within that envelope, you get a sequence of file operations.
You MUST include a header to specify the action you are taking.
Each operation starts with one of three headers:

*** Add File: <path> - create a new file. Every following line is a + line (the initial contents).
*** Delete File: <path> - remove an existing file. Nothing follows.
*** Update File: <path> - patch an existing file in place (optionally with a rename).

May be immediately followed by *** Move to: <new path> if you want to rename the file.
Then one or more “hunks”, each introduced by @@ (optionally followed by a hunk header).
Within a hunk each line starts with:

For instructions on [context_before] and [context_after]:
- By default, show 3 lines of code immediately above and 3 lines immediately below each change. If a change is within 3 lines of a previous change, do NOT duplicate the first change’s [context_after] lines in the second change’s [context_before] lines.
- If 3 lines of context is insufficient to uniquely identify the snippet of code within the file, use the @@ operator to indicate the class or function to which the snippet belongs. For instance, we might have:
@@ class BaseClass
[3 lines of pre-context]
- [old_code]
+ [new_code]
[3 lines of post-context]

- If a code block is repeated so many times in a class or function such that even a single `@@` statement and 3 lines of context cannot uniquely identify the snippet of code, you can use multiple `@@` statements to jump to the right context. For instance:

@@ class BaseClass
@@ 	 def method():
[3 lines of pre-context]
- [old_code]
+ [new_code]
[3 lines of post-context]

The full grammar definition is below:
Patch := Begin { FileOp } End
Begin := "*** Begin Patch" NEWLINE
End := "*** End Patch" NEWLINE
FileOp := AddFile | DeleteFile | UpdateFile
AddFile := "*** Add File: " path NEWLINE { "+" line NEWLINE }
DeleteFile := "*** Delete File: " path NEWLINE
UpdateFile := "*** Update File: " path NEWLINE [ MoveTo ] { Hunk }
MoveTo := "*** Move to: " newPath NEWLINE
Hunk := "@@" [ header ] NEWLINE { HunkLine } [ "*** End of File" NEWLINE ]
HunkLine := (" " | "-" | "+") text NEWLINE

A full patch can combine several operations:

*** Begin Patch
*** Add File: hello.txt
+Hello world
*** Update File: src/app.py
*** Move to: src/main.py
@@ def greet():
-print("Hi")
+print("Hello, world!")
*** Delete File: obsolete.txt
*** End Patch

It is important to remember:

- You must include a header with your intended action (Add/Delete/Update)
- You must prefix new lines with `+` even when creating a new file
- File references are relative to the working folder; absolute paths also work.
)";

// Codex's freeform apply_patch, verbatim from codex-rs/core/assets/tools/
// apply_patch.lark and apply_patch_spec.rs.
const char *apply_patch_freeform_description =
    "The `apply_patch` tool can be used to edit files. This is a FREEFORM tool, so do not wrap the "
    "patch in JSON.";

const char *apply_patch_grammar = R"(start: begin_patch hunk+ end_patch
begin_patch: "*** Begin Patch" LF
end_patch: "*** End Patch" LF?

hunk: add_hunk | delete_hunk | update_hunk
add_hunk: "*** Add File: " filename LF add_line+
delete_hunk: "*** Delete File: " filename LF
update_hunk: "*** Update File: " filename LF change_move? change?

filename: /(.+)/
add_line: "+" /(.*)/ LF -> line

change_move: "*** Move to: " filename LF
change: (change_context | change_line)+ eof_line?
change_context: ("@@" | "@@ " /(.+)/) LF
change_line: ("+" | "-" | " ") /(.*)/ LF
eof_line: "*** End of File" LF

%import common.LF
)";

// Claude Code's Edit, with MultiEdit's `edits` folded in.
const char *edit_file_description = R"(Performs exact string replacements in files.

Usage:
- Read the file with read_file before editing it.
- When editing text from read_file output, ensure you preserve the exact indentation (tabs/spaces) as it appears AFTER the line number prefix. The line number prefix format is: spaces + line number + tab. Everything after that tab is the actual file content to match. Never include any part of the line number prefix in the old_string or new_string.
- ALWAYS prefer editing existing files in the codebase. NEVER write new files unless explicitly required.
- Only use emojis if the user explicitly requests it. Avoid adding emojis to files unless asked.
- The edit will FAIL if `old_string` is not unique in the file. Either provide a larger string with more surrounding context to make it unique or use `replace_all` to change every instance of `old_string`.
- Use `replace_all` for replacing and renaming strings across the file. This parameter is useful if you want to rename a variable for instance.
- To make several changes to one file in a single call, pass them in `edits`. They apply in order, each to the result of the one before, and if any fails none are applied.
- An empty `old_string` creates a new file containing `new_string`.
- Straight quotes in `old_string` also match curly quotes in the file, and the replacement keeps the file's quote style.
)";

json property(const std::string &type, const std::string &description) {
    return {{"type", type}, {"description", description}};
}

ToolDef tool(std::string name, std::string description, const json &properties,
             const std::vector<std::string> &required) {
    json schema = {{"type", "object"}, {"properties", properties}, {"required", required}};
    return ToolDef{std::move(name), std::move(description), schema.dump()};
}

json args_of(const ToolCall &call) {
    json args = json::parse(call.input, nullptr, false);
    return args.is_object() ? args : json::object();
}

std::string text_arg(const json &args, const std::string &name) {
    return args.contains(name) && args[name].is_string() ? args[name].get<std::string>() : "";
}

long long int_arg(const json &args, const std::string &name) {
    if (!args.contains(name)) {
        return 0;
    }
    if (args[name].is_number()) {
        return args[name].get<long long>();
    }
    if (args[name].is_string()) {
        return std::atoll(args[name].get<std::string>().c_str());
    }
    return 0;
}

bool bool_arg(const json &args, const std::string &name) {
    if (!args.contains(name)) {
        return false;
    }
    return args[name].is_boolean() ? args[name].get<bool>() : args[name] == "true";
}

ToolResult result(const ToolCall &call, const std::string &text, bool failed = false) {
    ToolResult out;
    out.call_id = call.id;
    out.name = call.name;
    (failed ? out.error : out.output) = text;
    out.failed = failed;
    return out;
}

// --- Whole-file operations, where the turn's tools run -----------------------

json on_computer(const std::string &name, const json &input) {
    std::string output =
        Tunnel::shared().run(routed_device(), name, input.dump(), routed_folder());
    json parsed = json::parse(output, nullptr, false);
    if (parsed.is_discarded() || !parsed.is_object()) {
        return {{"error", output}};
    }
    return parsed;
}

std::optional<std::string> read_whole(const std::string &path, std::string &error) {
    if (!routed_device().empty()) {
        json reply = on_computer("fs_read", {{"path", path}});
        if (reply.contains("content") && reply["content"].is_string()) {
            return reply["content"].get<std::string>();
        }
        error = reply.value("error", "Could not read " + path + ".");
        return std::nullopt;
    }
    std::string resolved = resolve_path(path);
    std::error_code code;
    if (std::filesystem::is_directory(resolved, code)) {
        error = resolved + " is a folder. List it with a command instead.";
        return std::nullopt;
    }
    std::optional<std::string> contents = read_text_file(resolved);
    if (!contents) {
        error = "Could not read " + resolved + ": no such file.";
    }
    return contents;
}

std::string write_whole(const std::string &path, const std::string &contents) {
    if (!routed_device().empty()) {
        json reply = on_computer("fs_write", {{"path", path}, {"content", contents}});
        return reply.value("error", "");
    }
    std::string resolved = resolve_path(path);
    std::error_code code;
    std::filesystem::path parent = std::filesystem::path(resolved).parent_path();
    if (!parent.empty()) {
        std::filesystem::create_directories(parent, code);
    }
    std::ofstream file(resolved, std::ios::binary | std::ios::trunc);
    file << contents;
    return file ? "" : "Could not write " + resolved + ".";
}

std::string remove_whole(const std::string &path) {
    if (!routed_device().empty()) {
        return on_computer("fs_delete", {{"path", path}}).value("error", "");
    }
    std::string resolved = resolve_path(path);
    std::error_code code;
    return std::filesystem::remove(resolved, code) ? "" : "Could not delete " + resolved + ".";
}

// --- Tools -------------------------------------------------------------------

ToolResult read_file(const ToolCall &call, const json &args) {
    std::string path = text_arg(args, "path");
    path = path.empty() ? text_arg(args, "file_path") : path;
    std::string error;
    std::optional<std::string> contents = read_whole(path, error);
    if (!contents) {
        return result(call, error, true);
    }
    if (contents->empty()) {
        return result(call, path + " is empty.");
    }
    long long offset = std::max(1LL, int_arg(args, "offset"));
    long long limit = int_arg(args, "limit");
    limit = limit <= 0 ? default_read_lines : limit;
    std::string out;
    long long number = 0;
    long long shown_last = 0;
    std::size_t start = 0;
    while (start < contents->size()) {
        std::size_t end = contents->find('\n', start);
        if (end == std::string::npos) {
            end = contents->size();
        }
        ++number;
        if (number >= offset && number < offset + limit && out.size() < max_read_bytes) {
            std::string line = contents->substr(start, end - start);
            if (!line.empty() && line.back() == '\r') {
                line.pop_back();
            }
            if (line.size() > max_line_length) {
                line.resize(max_line_length);
                line += " [line cut]";
            }
            std::string label = std::to_string(number);
            out += std::string(label.size() < 6 ? 6 - label.size() : 0, ' ') + label + "\t" +
                   line + "\n";
            shown_last = number;
        }
        start = end + 1;
    }
    if (shown_last == 0) {
        return result(call, path + " has " + std::to_string(number) + " lines; offset " +
                                std::to_string(offset) + " is past the end.",
                      true);
    }
    if (offset > 1 || shown_last < number) {
        out += "[Showed lines " + std::to_string(offset) + "-" + std::to_string(shown_last) +
               " of " + std::to_string(number) + ".]\n";
    }
    return result(call, out);
}

// --- edit_file: Claude Code's Edit and MultiEdit -----------------------------

// Curly quotes read as straight ones, so text a model typed with straight
// quotes still finds a file written with curly ones. Works on UTF-8 bytes:
// each curly quote is three bytes, so a map back to the file is kept.
std::string straight_quotes(const std::string &text, std::vector<std::size_t> *origin = nullptr) {
    std::string out;
    for (std::size_t at = 0; at < text.size();) {
        if (text.compare(at, 2, "\xE2\x80") == 0 && at + 2 < text.size()) {
            unsigned char last = static_cast<unsigned char>(text[at + 2]);
            char plain = last == 0x98 || last == 0x99 ? '\'' : last == 0x9C || last == 0x9D ? '"' : 0;
            if (plain) {
                if (origin) {
                    origin->push_back(at);
                }
                out += plain;
                at += 3;
                continue;
            }
        }
        if (origin) {
            origin->push_back(at);
        }
        out += text[at++];
    }
    if (origin) {
        origin->push_back(text.size());
    }
    return out;
}

// Gives `replacement` the file's curly quotes when the matched text used
// them: opening after a space or bracket, closing elsewhere.
std::string with_file_quotes(const std::string &matched, const std::string &replacement) {
    bool curly_single = matched.find("\xE2\x80\x98") != std::string::npos ||
                        matched.find("\xE2\x80\x99") != std::string::npos;
    bool curly_double = matched.find("\xE2\x80\x9C") != std::string::npos ||
                        matched.find("\xE2\x80\x9D") != std::string::npos;
    if (!curly_single && !curly_double) {
        return replacement;
    }
    std::string out;
    for (std::size_t at = 0; at < replacement.size(); ++at) {
        char c = replacement[at];
        bool opening = at == 0 || std::isspace(static_cast<unsigned char>(replacement[at - 1])) ||
                       std::strchr("([{", replacement[at - 1]);
        if (c == '"' && curly_double) {
            out += opening ? "\xE2\x80\x9C" : "\xE2\x80\x9D";
        } else if (c == '\'' && curly_single) {
            bool apostrophe = at > 0 && std::isalnum(static_cast<unsigned char>(replacement[at - 1]));
            out += opening && !apostrophe ? "\xE2\x80\x98" : "\xE2\x80\x99";
        } else {
            out += c;
        }
    }
    return out;
}

// The text as typed without read_file's "     12\t" prefixes, when every
// line carries one; nullopt when they don't.
std::optional<std::string> without_line_numbers(const std::string &text) {
    static const std::regex prefix(R"(^ *\d+\t)");
    std::string out;
    std::size_t start = 0;
    bool any = false;
    while (start <= text.size()) {
        std::size_t end = text.find('\n', start);
        std::string line = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
        std::smatch found;
        if (!line.empty()) {
            if (!std::regex_search(line, found, prefix)) {
                return std::nullopt;
            }
            line = found.suffix();
            any = true;
        }
        out += line;
        if (end == std::string::npos) {
            break;
        }
        out += '\n';
        start = end + 1;
    }
    return any ? std::optional(out) : std::nullopt;
}

std::size_t line_of(const std::string &text, std::size_t offset) {
    return 1 + static_cast<std::size_t>(std::count(text.begin(), text.begin() + static_cast<std::ptrdiff_t>(offset), '\n'));
}

// What one edit matched in the file: where, and the file's own text there.
struct Match {
    std::vector<std::size_t> offsets;
    std::string text;
    std::string new_string;
};

// Finds `old_string` exactly, then with straight quotes, then without
// read_file's line-number prefixes. Deleting whole lines takes their newline.
std::optional<Match> find_edit(const std::string &contents, std::string old_string, std::string new_string) {
    auto exact = [&contents](const std::string &find) {
        std::vector<std::size_t> offsets;
        for (std::size_t at = contents.find(find); at != std::string::npos; at = contents.find(find, at + find.size())) {
            offsets.push_back(at);
        }
        return offsets;
    };
    for (int attempt = 0; attempt < 2; ++attempt) {
        if (new_string.empty() && !old_string.empty() && old_string.back() != '\n') {
            std::vector<std::size_t> with_newline = exact(old_string + "\n");
            if (!with_newline.empty() && with_newline.size() == exact(old_string).size()) {
                return Match{with_newline, old_string + "\n", new_string};
            }
        }
        if (std::vector<std::size_t> offsets = exact(old_string); !offsets.empty()) {
            return Match{offsets, old_string, new_string};
        }
        std::vector<std::size_t> origin;
        std::string plain = straight_quotes(contents, &origin);
        std::string want = straight_quotes(old_string);
        std::vector<std::size_t> offsets;
        std::string matched;
        for (std::size_t at = plain.find(want); at != std::string::npos; at = plain.find(want, at + want.size())) {
            std::size_t begin = origin[at];
            std::size_t end = origin[at + want.size()];
            if (offsets.empty()) {
                matched = contents.substr(begin, end - begin);
            } else if (contents.compare(begin, end - begin, matched) != 0) {
                // Different spellings of the same text can't share one replacement.
                break;
            }
            offsets.push_back(begin);
        }
        if (!offsets.empty()) {
            return Match{offsets, matched, with_file_quotes(matched, new_string)};
        }
        std::optional<std::string> bare_old = without_line_numbers(old_string);
        if (!bare_old) {
            break;
        }
        old_string = *bare_old;
        new_string = without_line_numbers(new_string).value_or(new_string);
    }
    return std::nullopt;
}

struct EditSpec {
    std::string old_string;
    std::string new_string;
    bool replace_all = false;
};

// Applies one edit to `contents`, answering an error in Claude Code's words,
// or empty. `first_line` is where the edit landed.
std::string apply_edit(std::string &contents, const EditSpec &edit, std::size_t &first_line) {
    if (edit.old_string == edit.new_string) {
        return "No changes to make: old_string and new_string are exactly the same.";
    }
    std::optional<Match> match = find_edit(contents, edit.old_string, edit.new_string);
    if (!match) {
        std::string hint;
        std::string first = edit.old_string.substr(0, edit.old_string.find('\n'));
        std::size_t start = first.find_first_not_of(" \t");
        first = start == std::string::npos ? "" : first.substr(start);
        if (first.size() >= 8) {
            if (std::size_t at = contents.find(first); at != std::string::npos) {
                hint = "\nThe first line appears at line " + std::to_string(line_of(contents, at)) +
                       "; read the file around it and copy the text exactly, including whitespace.";
            }
        }
        return "String to replace not found in file.\nString: " + edit.old_string + hint;
    }
    if (match->offsets.size() > 1 && !edit.replace_all) {
        std::string lines;
        for (std::size_t index = 0; index < match->offsets.size() && index < 10; ++index) {
            lines += (index ? ", " : "") + std::to_string(line_of(contents, match->offsets[index]));
        }
        return "Found " + std::to_string(match->offsets.size()) +
               " matches of the string to replace, but replace_all is false. To replace all occurrences, "
               "set replace_all to true. To replace only one occurrence, please provide more context to "
               "uniquely identify the instance.\nString: " +
               edit.old_string + "\nMatches start at lines " + lines + ".";
    }
    first_line = line_of(contents, match->offsets.front());
    std::string updated;
    std::size_t at = 0;
    for (std::size_t offset : match->offsets) {
        updated += contents.substr(at, offset - at) + match->new_string;
        at = offset + match->text.size();
    }
    contents = updated + contents.substr(at);
    return "";
}

// Lines around `line`, numbered the way read_file numbers them.
std::string snippet(const std::string &contents, std::size_t line, std::size_t span) {
    std::size_t from = line > 4 ? line - 4 : 1;
    std::size_t to = line + span + 4;
    std::string out;
    std::size_t number = 1;
    for (std::size_t start = 0; start <= contents.size() && number <= to; ++number) {
        std::size_t end = contents.find('\n', start);
        if (end == std::string::npos && start == contents.size()) {
            break;
        }
        if (number >= from) {
            std::string label = std::to_string(number);
            out += std::string(label.size() < 6 ? 6 - label.size() : 0, ' ') + label + "\t" +
                   contents.substr(start, end == std::string::npos ? std::string::npos : end - start) + "\n";
        }
        if (end == std::string::npos) {
            break;
        }
        start = end + 1;
    }
    return out;
}

ToolResult edit_file(const ToolCall &call, const json &args) {
    std::string path = text_arg(args, "path");
    path = path.empty() ? text_arg(args, "file_path") : path;
    if (path.empty()) {
        return result(call, "path is empty.", true);
    }
    std::vector<EditSpec> edits;
    if (args.contains("edits") && args["edits"].is_array()) {
        for (const json &entry : args["edits"]) {
            if (entry.is_object()) {
                edits.push_back({text_arg(entry, "old_string"), text_arg(entry, "new_string"),
                                 bool_arg(entry, "replace_all")});
            }
        }
    }
    if (args.contains("old_string") || edits.empty()) {
        edits.insert(edits.begin(), {text_arg(args, "old_string"), text_arg(args, "new_string"),
                                     bool_arg(args, "replace_all")});
    }

    std::string error;
    std::optional<std::string> contents = read_whole(path, error);
    // An empty old_string creates the file, or fills an empty one.
    if (edits.size() == 1 && edits.front().old_string.empty()) {
        if (contents && !contents->empty()) {
            return result(call, "Cannot create new file - file already exists.", true);
        }
        if (std::string failed = write_whole(path, edits.front().new_string); !failed.empty()) {
            return result(call, failed, true);
        }
        return result(call, "File created successfully at: " + path);
    }
    if (!contents) {
        return result(call, error, true);
    }

    // Every edit applies to the result of the one before; any failure leaves
    // the file untouched.
    std::string updated = *contents;
    std::size_t first_line = 0;
    std::size_t span = 0;
    for (std::size_t index = 0; index < edits.size(); ++index) {
        if (edits[index].old_string.empty()) {
            return result(call, "Edit " + std::to_string(index + 1) + ": old_string is empty.", true);
        }
        std::size_t line = 0;
        if (std::string failed = apply_edit(updated, edits[index], line); !failed.empty()) {
            std::string label = edits.size() > 1 ? "Edit " + std::to_string(index + 1) + " of " +
                                                       std::to_string(edits.size()) + " failed; nothing was changed. "
                                                 : "";
            return result(call, label + failed, true);
        }
        if (index == 0) {
            first_line = line;
            span = static_cast<std::size_t>(std::count(edits[index].new_string.begin(),
                                                       edits[index].new_string.end(), '\n'));
        }
    }
    if (std::string failed = write_whole(path, updated); !failed.empty()) {
        return result(call, failed, true);
    }
    if (edits.size() == 1 && edits.front().replace_all) {
        return result(call, "The file " + path + " has been updated. All occurrences of '" +
                                edits.front().old_string + "' were successfully replaced with '" +
                                edits.front().new_string + "'.");
    }
    if (edits.size() > 1) {
        return result(call, "Applied " + std::to_string(edits.size()) + " edits to " + path + ".");
    }
    return result(call, "The file " + path +
                            " has been updated. Here's the result of running `cat -n` on a snippet of the "
                            "edited file:\n" +
                            snippet(updated, first_line, span));
}

ToolResult write_file(const ToolCall &call, const json &args) {
    std::string path = text_arg(args, "path");
    path = path.empty() ? text_arg(args, "file_path") : path;
    if (path.empty()) {
        return result(call, "path is empty.", true);
    }
    if (std::string failed = write_whole(path, text_arg(args, "content")); !failed.empty()) {
        return result(call, failed, true);
    }
    return result(call, "Wrote " + path + ".");
}

ToolResult apply_patch(const ToolCall &call, const json &args) {
    std::string patch = text_arg(args, "input");
    if (patch.empty()) {
        patch = text_arg(args, "patch");
    }
    PatchFiles files;
    files.read = [](const std::string &path, std::string &error) { return read_whole(path, error); };
    files.write = write_whole;
    files.remove = remove_whole;
    files.resolve = resolve_path;
    PatchOutcome outcome = apply_patch_text(patch, files);
    return result(call, outcome.report, !outcome.ok);
}

// Searches with the ripgrep crates linked into the core, or, for a turn routed
// to a computer, with the same crates linked into its Tunnel host.
ToolResult grep(const ToolCall &call, const json &args) {
    json reply = routed_device().empty() ? json::parse(search_files(args.dump()), nullptr, false)
                                         : on_computer("grep", args);
    if (reply.is_object() && reply.contains("output") && reply["output"].is_string()) {
        return result(call, reply["output"].get<std::string>());
    }
    std::string error = reply.is_object() ? reply.value("error", "") : "";
    if (error.rfind("unknown tool", 0) == 0) {
        error = "Native search is unavailable on this computer's Harmony. Use the command tool "
                "for a read-only `rg` or `grep` fallback on the same computer.";
    }
    return result(call, error.empty() ? "The search answered nothing." : error, true);
}

}  // namespace

// Any model whose name says "gpt" edits the way Codex has it edit; every
// other model gets edit_file and write_file.
EditStyle edit_style_for(const std::string &model) {
    std::string name = model;
    std::transform(name.begin(), name.end(), name.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return name.find("gpt") != std::string::npos ? EditStyle::Patch : EditStyle::Replace;
}

std::vector<ToolDef> file_tools(EditStyle style) {
    std::vector<ToolDef> tools;
    tools.push_back(tool(
        "read_file",
        "Read a text file. Answers its lines numbered from 1, like `cat -n`, up to 2000 lines "
        "from `offset`. Read a long file in parts with `offset` and `limit`. Lines longer than "
        "2000 characters are cut. If this tool errors or cannot access the requested path, use "
        "the command tool for a read-only shell fallback such as `sed` or `cat` on the same computer.",
        {{"path", property("string", "The file to read, absolute or relative to the folder.")},
         {"offset", property("integer", "The line to start at, from 1. Defaults to 1.")},
         {"limit", property("integer", "How many lines to read. Defaults to 2000.")}},
        {"path"}));
    json output_mode = property(
        "string",
        "Output mode: \"content\" shows matching lines (supports -A/-B/-C context, -n line "
        "numbers, head_limit), \"files_with_matches\" shows file paths (supports head_limit), "
        "\"count\" shows match counts (supports head_limit). Defaults to \"files_with_matches\".");
    output_mode["enum"] = {"content", "files_with_matches", "count"};
    tools.push_back(tool(
        "grep", grep_description,
        {{"pattern",
          property("string", "The regular expression pattern to search for in file contents")},
         {"path", property("string",
                           "File or directory to search in (rg PATH). Defaults to the current "
                           "working directory.")},
         {"glob", property("string",
                           "Glob pattern to filter files (e.g. \"*.js\", \"*.{ts,tsx}\") - maps "
                           "to rg --glob")},
         {"output_mode", output_mode},
         {"-B", property("number",
                         "Number of lines to show before each match (rg -B). Requires "
                         "output_mode: \"content\", ignored otherwise.")},
         {"-A", property("number",
                         "Number of lines to show after each match (rg -A). Requires "
                         "output_mode: \"content\", ignored otherwise.")},
         {"-C", property("number",
                         "Number of lines to show before and after each match (rg -C). "
                         "Requires output_mode: \"content\", ignored otherwise.")},
         {"-n", property("boolean",
                         "Show line numbers in output (rg -n). Requires output_mode: "
                         "\"content\", ignored otherwise. Defaults to true.")},
         {"-i", property("boolean", "Case insensitive search (rg -i)")},
         {"type", property("string",
                           "File type to search (rg --type). Common types: js, py, rust, go, "
                           "java, etc. More efficient than include for standard file types.")},
         {"head_limit",
          property("number",
                   "Limit output to first N lines/entries, equivalent to \"| head -N\". Works "
                   "across all output modes: content (limits output lines), files_with_matches "
                   "(limits file paths), count (limits count entries). Defaults to 250 when "
                   "unspecified. Pass 0 for unlimited (use sparingly - large result sets waste "
                   "context).")},
         {"offset", property("number",
                             "Skip first N lines/entries before applying head_limit, equivalent "
                             "to \"| tail -n +N | head -N\". Works across all output modes. "
                             "Defaults to 0.")},
         {"multiline", property("boolean",
                                "Enable multiline mode where . matches newlines and patterns can "
                                "span lines (rg -U --multiline-dotall). Default: false.")}},
        {"pattern"}));
    if (style == EditStyle::Patch) {
        // As Codex offers it: the freeform tool with its Lark grammar, and no
        // other editing tool. Backends without freeform tools get the JSON
        // form Codex used before, a single `input` string.
        ToolDef patch = tool(
            "apply_patch", apply_patch_description,
            {{"input", property("string", "The entire contents of the apply_patch command")}},
            {"input"});
        patch.grammar = apply_patch_grammar;
        patch.freeform_description = apply_patch_freeform_description;
        tools.push_back(std::move(patch));
        return tools;
    }
    json edit = {{"type", "object"},
                 {"properties",
                  {{"old_string", property("string", "The text to replace")},
                   {"new_string",
                    property("string", "The text to replace it with (must be different from old_string)")},
                   {"replace_all",
                    property("boolean", "Replace all occurences of old_string (default false)")}}},
                 {"required", {"old_string", "new_string"}}};
    json edits = {{"type", "array"},
                  {"items", edit},
                  {"description",
                   "Several edits to make to the same file, in order, each to the result of the one "
                   "before. All of them apply or none do. Use instead of, or after, old_string and "
                   "new_string."}};
    tools.push_back(tool("edit_file", edit_file_description,
                         {{"path", property("string",
                                            "The file to modify, absolute or relative to the folder")},
                          {"old_string", property("string", "The text to replace")},
                          {"new_string", property("string",
                                                  "The text to replace it with (must be different from "
                                                  "old_string)")},
                          {"replace_all", property("boolean",
                                                   "Replace all occurences of old_string (default false)")},
                          {"edits", edits}},
                         {"path"}));
    tools.push_back(tool(
        "write_file",
        "Writes a file to the local filesystem.\n\nUsage:\n- This tool will overwrite the existing "
        "file if there is one at the provided path.\n- If this is an existing file, you MUST use the "
        "read_file tool first to read the file's contents.\n- ALWAYS prefer editing existing files "
        "with edit_file. NEVER write new files unless explicitly required.\n- Missing parent "
        "folders are created.",
        {{"path", property("string", "The file to write, absolute or relative to the folder")},
         {"content", property("string", "The content to write to the file")}},
        {"path", "content"}));
    return tools;
}

std::optional<ToolResult> run_file_tool(const ToolCall &call) {
    json args = args_of(call);
    if (call.name == "read_file") {
        return read_file(call, args);
    }
    if (call.name == "edit_file") {
        return edit_file(call, args);
    }
    if (call.name == "write_file") {
        return write_file(call, args);
    }
    if (call.name == "apply_patch") {
        return apply_patch(call, args);
    }
    if (call.name == "grep") {
        return grep(call, args);
    }
    return std::nullopt;
}

std::string resolve_path(const std::string &path) {
    if (path == "~" || path.rfind("~/", 0) == 0) {
        const char *home = std::getenv("HOME");
        return (home ? std::string(home) : "") + path.substr(1);
    }
    const std::string &folder = routed_folder();
    if (folder.empty() || path.empty() || path[0] == '/') {
        return path.empty() ? folder : path;
    }
    return folder + "/" + path;
}

std::string file_tool_detail(const ToolCall &call) {
    json args = args_of(call);
    if (call.name == "apply_patch") {
        std::string joined;
        for (const std::string &path : patch_paths(text_arg(args, "input"))) {
            joined += (joined.empty() ? "" : ", ") + path;
        }
        return joined;
    }
    if (call.name == "grep") {
        return text_arg(args, "pattern");
    }
    return text_arg(args, "path");
}

std::string file_tool_path(const ToolCall &call) {
    json args = args_of(call);
    if (call.name == "apply_patch") {
        std::vector<std::string> paths = patch_paths(text_arg(args, "input"));
        return paths.empty() ? "" : resolve_path(paths.front());
    }
    if (call.name == "read_file" || call.name == "edit_file" || call.name == "write_file") {
        return resolve_path(text_arg(args, "path"));
    }
    return "";
}

}  // namespace harmony
