// A port of OpenAI Codex's apply_patch (codex-rs/apply-patch): the lenient
// parser (parser.rs and streaming_parser.rs), seek_sequence.rs, and the
// default NormalizeToLf update in file_update.rs. Each step keeps Codex's
// order, leniency and messages so GPT models see what they were trained on.

#include "harmony/apply_patch.h"

#include <algorithm>
#include <cstdint>
#include <set>

namespace harmony {
namespace {

const std::string begin_marker = "*** Begin Patch";
const std::string end_marker = "*** End Patch";
const std::string add_marker = "*** Add File: ";
const std::string delete_marker = "*** Delete File: ";
const std::string update_marker = "*** Update File: ";
const std::string move_marker = "*** Move to: ";
const std::string eof_marker = "*** End of File";
const std::string context_marker = "@@ ";
const std::string empty_context_marker = "@@";
const std::string environment_marker = "*** Environment ID:";
const std::string valid_headers =
    "Valid hunk headers: '*** Add File: {path}', '*** Delete File: {path}', '*** Update File: {path}'";

// --- Text, the way Rust's str sees it -------------------------------------

bool starts_with(const std::string &text, const std::string &prefix) {
    return text.rfind(prefix, 0) == 0;
}

bool ends_with(const std::string &text, const std::string &suffix) {
    return text.size() >= suffix.size() &&
           text.compare(text.size() - suffix.size(), suffix.size(), suffix) == 0;
}

// Decodes the UTF-8 code point at `at`; invalid bytes stand for themselves.
char32_t decode(const std::string &text, std::size_t at, std::size_t &length) {
    unsigned char lead = static_cast<unsigned char>(text[at]);
    int extra = lead < 0x80 ? 0 : (lead >> 5) == 6 ? 1 : (lead >> 4) == 14 ? 2 : (lead >> 3) == 30 ? 3 : -1;
    length = 1;
    if (extra <= 0 || at + static_cast<std::size_t>(extra) >= text.size()) {
        return lead;
    }
    char32_t point = lead & (0x3F >> extra);
    for (int index = 1; index <= extra; ++index) {
        unsigned char next = static_cast<unsigned char>(text[at + index]);
        if ((next >> 6) != 2) {
            length = 1;
            return lead;
        }
        point = (point << 6) | (next & 0x3F);
    }
    length = static_cast<std::size_t>(extra) + 1;
    return point;
}

std::vector<char32_t> code_points(const std::string &text) {
    std::vector<char32_t> points;
    for (std::size_t at = 0; at < text.size();) {
        std::size_t length = 1;
        points.push_back(decode(text, at, length));
        at += length;
    }
    return points;
}

// Unicode White_Space, what Rust's trim() removes.
bool white_space(char32_t c) {
    return (c >= 0x09 && c <= 0x0D) || c == 0x20 || c == 0x85 || c == 0xA0 || c == 0x1680 ||
           (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F ||
           c == 0x205F || c == 0x3000;
}

// The byte range left after trimming white space from either end.
std::string trimmed(const std::string &text, bool start, bool end) {
    std::size_t from = 0;
    std::size_t to = text.size();
    if (start) {
        while (from < to) {
            std::size_t length = 1;
            if (!white_space(decode(text, from, length))) {
                break;
            }
            from += length;
        }
    }
    if (end) {
        while (to > from) {
            std::size_t at = to - 1;
            while (at > from && (static_cast<unsigned char>(text[at]) >> 6) == 2) {
                --at;
            }
            std::size_t length = 1;
            char32_t point = decode(text, at, length);
            if (at + length != to || !white_space(point)) {
                break;
            }
            to = at;
        }
    }
    return text.substr(from, to - from);
}

std::string trim(const std::string &text) {
    return trimmed(text, true, true);
}

std::string trim_end(const std::string &text) {
    return trimmed(text, false, true);
}

// Rust's str::lines: split at \n, drop one \r before it, no final empty line.
std::vector<std::string> rust_lines(const std::string &text) {
    std::vector<std::string> lines;
    std::size_t start = 0;
    while (start < text.size()) {
        std::size_t end = text.find('\n', start);
        std::string line = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
        if (end != std::string::npos && !line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        lines.push_back(std::move(line));
        if (end == std::string::npos) {
            break;
        }
        start = end + 1;
    }
    return lines;
}

std::vector<std::string> split_newlines(const std::string &text) {
    std::vector<std::string> parts;
    std::size_t start = 0;
    while (true) {
        std::size_t end = text.find('\n', start);
        if (end == std::string::npos) {
            parts.push_back(text.substr(start));
            return parts;
        }
        parts.push_back(text.substr(start, end - start));
        start = end + 1;
    }
}

std::string join(const std::vector<std::string> &lines, const std::string &separator) {
    std::string out;
    for (std::size_t index = 0; index < lines.size(); ++index) {
        out += (index ? separator : "") + lines[index];
    }
    return out;
}

// --- Parsing (parser.rs, streaming_parser.rs) -----------------------------

struct Chunk {
    std::optional<std::string> change_context;
    std::vector<std::string> old_lines;
    std::vector<std::string> new_lines;
    bool is_end_of_file = false;
};

struct Hunk {
    enum class Kind { Add, Delete, Update } kind = Kind::Add;
    std::string path;
    std::optional<std::string> move_path;
    std::string contents;
    std::vector<Chunk> chunks;
};

// ParseError's Display: "invalid patch: ..." or "invalid hunk at line N, ...".
struct ParseError {
    std::string message;
};

ParseError invalid_patch(const std::string &message) {
    return {"invalid patch: " + message};
}

ParseError invalid_hunk(const std::string &message, std::size_t line_number) {
    return {"invalid hunk at line " + std::to_string(line_number) + ", " + message};
}

std::string unexpected_line(const std::string &line) {
    return "Unexpected line found in update hunk: '" + line +
           "'. Every line should start with ' ' (context line), '+' (added line), or '-' "
           "(removed line)";
}

class StreamingParser {
public:
    std::optional<ParseError> push(const std::string &patch) {
        for (char c : patch) {
            if (c == '\n') {
                std::string line = std::move(buffer_);
                buffer_.clear();
                if (!line.empty() && line.back() == '\r') {
                    line.pop_back();
                }
                ++line_number_;
                if (std::optional<ParseError> error = process(line)) {
                    return error;
                }
            } else {
                buffer_ += c;
            }
        }
        return std::nullopt;
    }

    std::optional<ParseError> finish() {
        if (!buffer_.empty()) {
            std::string line = std::move(buffer_);
            buffer_.clear();
            ++line_number_;
            if (trim(line) == end_marker) {
                if (std::optional<ParseError> error = ensure_update_not_empty(trim(line))) {
                    return error;
                }
                mode_ = Mode::Ended;
            } else if (std::optional<ParseError> error = process(line)) {
                return error;
            }
        }
        if (mode_ != Mode::Ended) {
            return invalid_patch("The last line of the patch must be '*** End Patch'");
        }
        return std::nullopt;
    }

    std::vector<Hunk> hunks;

private:
    enum class Mode { NotStarted, Started, Add, Delete, Update, Ended };

    std::optional<ParseError> ensure_update_not_empty(const std::string &line) const {
        if (hunks.empty() || hunks.back().kind != Hunk::Kind::Update) {
            return std::nullopt;
        }
        const Hunk &hunk = hunks.back();
        if (hunk.chunks.empty() && mode_ == Mode::Update) {
            return invalid_hunk("Update file hunk for path '" + hunk.path + "' is empty",
                                hunk_line_number_);
        }
        if (!hunk.chunks.empty() && hunk.chunks.back().old_lines.empty() &&
            hunk.chunks.back().new_lines.empty()) {
            if (line == end_marker) {
                return invalid_hunk("Update hunk does not contain any lines", line_number_);
            }
            return invalid_hunk(unexpected_line(line), line_number_);
        }
        return std::nullopt;
    }

    // Whether `line` was a file header or the end; sets `error` when it was
    // one that cannot follow.
    bool header_or_end(const std::string &line, std::optional<ParseError> &error) {
        if (mode_ == Mode::Started && starts_with(line, environment_marker)) {
            std::string id = trim(line.substr(environment_marker.size()));
            if (environment_seen_) {
                error = invalid_patch("apply_patch environment_id cannot be specified more than once");
            } else if (id.empty()) {
                error = invalid_patch("apply_patch environment_id cannot be empty");
            }
            environment_seen_ = true;
            return true;
        }
        auto open = [&](Hunk::Kind kind, const std::string &marker, Mode mode) {
            if ((error = ensure_update_not_empty(line))) {
                return;
            }
            Hunk hunk;
            hunk.kind = kind;
            hunk.path = line.substr(marker.size());
            hunks.push_back(std::move(hunk));
            mode_ = mode;
            if (mode == Mode::Update) {
                hunk_line_number_ = line_number_;
            }
        };
        if (line == end_marker) {
            error = ensure_update_not_empty(line);
            mode_ = Mode::Ended;
            return true;
        }
        if (starts_with(line, add_marker)) {
            open(Hunk::Kind::Add, add_marker, Mode::Add);
            return true;
        }
        if (starts_with(line, delete_marker)) {
            open(Hunk::Kind::Delete, delete_marker, Mode::Delete);
            return true;
        }
        if (starts_with(line, update_marker)) {
            open(Hunk::Kind::Update, update_marker, Mode::Update);
            return true;
        }
        return false;
    }

    std::optional<ParseError> process(const std::string &line) {
        std::string stripped = trim(line);
        std::optional<ParseError> error;
        switch (mode_) {
        case Mode::NotStarted:
            if (stripped == begin_marker) {
                mode_ = Mode::Started;
                return std::nullopt;
            }
            return invalid_patch("The first line of the patch must be '*** Begin Patch'");
        case Mode::Started:
        case Mode::Delete:
            if (header_or_end(stripped, error)) {
                return error;
            }
            return invalid_hunk("'" + stripped + "' is not a valid hunk header. " + valid_headers,
                                line_number_);
        case Mode::Add:
            if (header_or_end(stripped, error)) {
                return error;
            }
            if (starts_with(line, "+")) {
                hunks.back().contents += line.substr(1) + "\n";
                return std::nullopt;
            }
            return invalid_hunk("'" + stripped + "' is not a valid hunk header. " + valid_headers,
                                line_number_);
        case Mode::Update:
            return update_line(line);
        case Mode::Ended:
            if (stripped.empty()) {
                return std::nullopt;
            }
            return invalid_patch("The last line of the patch must be '*** End Patch'");
        }
        return std::nullopt;
    }

    std::optional<ParseError> update_line(const std::string &line) {
        std::string update = trim_end(line);
        std::optional<ParseError> error;
        if (header_or_end(update, error)) {
            return error;
        }
        Hunk &hunk = hunks.back();
        std::vector<Chunk> &chunks = hunk.chunks;
        auto is_context = [&] { return update == empty_context_marker || starts_with(update, context_marker); };
        auto last_empty = [&] {
            return !chunks.empty() && chunks.back().old_lines.empty() && chunks.back().new_lines.empty();
        };
        if (!chunks.empty() && chunks.back().is_end_of_file) {
            if (update.empty()) {
                return std::nullopt;
            }
            if (!is_context()) {
                return invalid_hunk(
                    "Expected update hunk to start with a @@ context marker, got: '" + line + "'",
                    line_number_);
            }
        }
        if (chunks.empty() && !hunk.move_path && starts_with(update, move_marker)) {
            hunk.move_path = update.substr(move_marker.size());
            return std::nullopt;
        }
        if (is_context() && last_empty()) {
            return invalid_hunk(unexpected_line(line), line_number_);
        }
        if (update == empty_context_marker) {
            chunks.emplace_back();
            return std::nullopt;
        }
        if (starts_with(update, context_marker)) {
            Chunk chunk;
            chunk.change_context = update.substr(context_marker.size());
            chunks.push_back(std::move(chunk));
            return std::nullopt;
        }
        if (update == eof_marker) {
            if (last_empty()) {
                return invalid_hunk("Update hunk does not contain any lines", line_number_);
            }
            if (!chunks.empty()) {
                chunks.back().is_end_of_file = true;
            }
            return std::nullopt;
        }
        char mark = line.empty() ? '\0' : line[0];
        if (line.empty() || mark == ' ' || mark == '+' || mark == '-') {
            if (chunks.empty()) {
                chunks.emplace_back();
            }
            Chunk &chunk = chunks.back();
            std::string text = line.empty() ? "" : line.substr(1);
            if (mark != '+') {
                chunk.old_lines.push_back(text);
            }
            if (mark != '-') {
                chunk.new_lines.push_back(text);
            }
            return std::nullopt;
        }
        if (!chunks.empty() && (!chunks.back().old_lines.empty() || !chunks.back().new_lines.empty())) {
            return invalid_hunk("Expected update hunk to start with a @@ context marker, got: '" + line + "'",
                                line_number_);
        }
        return invalid_hunk(unexpected_line(line), line_number_);
    }

    Mode mode_ = Mode::NotStarted;
    std::string buffer_;
    std::size_t line_number_ = 0;
    std::size_t hunk_line_number_ = 0;
    bool environment_seen_ = false;
};

std::optional<ParseError> check_boundaries(const std::vector<std::string> &lines) {
    std::optional<std::string> first = lines.empty() ? std::nullopt : std::optional(trim(lines.front()));
    std::optional<std::string> last = lines.empty() ? std::nullopt : std::optional(trim(lines.back()));
    if (first && last && *first == begin_marker && *last == end_marker) {
        return std::nullopt;
    }
    if (first && *first != begin_marker) {
        return invalid_patch("The first line of the patch must be '*** Begin Patch'");
    }
    return invalid_patch("The last line of the patch must be '*** End Patch'");
}

// parse_patch in Lenient mode, which every model gets in Codex: a patch
// wrapped in a heredoc (<<EOF, <<'EOF' or <<"EOF" ... EOF) is unwrapped.
std::optional<ParseError> parse(const std::string &patch, std::vector<Hunk> &hunks) {
    std::vector<std::string> lines = rust_lines(trim(patch));
    if (std::optional<ParseError> error = check_boundaries(lines)) {
        bool heredoc = lines.size() >= 4 &&
                       (lines.front() == "<<EOF" || lines.front() == "<<'EOF'" || lines.front() == "<<\"EOF\"") &&
                       ends_with(lines.back(), "EOF");
        if (!heredoc) {
            return error;
        }
        lines = std::vector<std::string>(lines.begin() + 1, lines.end() - 1);
        if (std::optional<ParseError> inner = check_boundaries(lines)) {
            return inner;
        }
    }
    StreamingParser parser;
    if (std::optional<ParseError> error = parser.push(join(lines, "\n"))) {
        return error;
    }
    if (std::optional<ParseError> error = parser.finish()) {
        return error;
    }
    hunks = std::move(parser.hunks);
    return std::nullopt;
}

// --- Matching (seek_sequence.rs) ------------------------------------------

std::vector<char32_t> normalised(const std::string &line) {
    std::vector<char32_t> points = code_points(trim(line));
    for (char32_t &c : points) {
        switch (c) {
        case 0x2010: case 0x2011: case 0x2012: case 0x2013: case 0x2014: case 0x2015: case 0x2212:
            c = '-';
            break;
        case 0x2018: case 0x2019: case 0x201A: case 0x201B:
            c = '\'';
            break;
        case 0x201C: case 0x201D: case 0x201E: case 0x201F:
            c = '"';
            break;
        case 0x00A0: case 0x2002: case 0x2003: case 0x2004: case 0x2005: case 0x2006: case 0x2007:
        case 0x2008: case 0x2009: case 0x200A: case 0x202F: case 0x205F: case 0x3000:
            c = ' ';
            break;
        default:
            break;
        }
    }
    return points;
}

// Exact, then ignoring trailing white space, then ignoring white space at
// both ends, then with typographic punctuation and spaces made ASCII. With
// `eof`, the search starts where the pattern would end the file.
std::optional<std::size_t> seek_sequence(const std::vector<std::string> &lines,
                                         const std::vector<std::string> &pattern, std::size_t start,
                                         bool eof) {
    if (pattern.empty()) {
        return start;
    }
    if (pattern.size() > lines.size()) {
        return std::nullopt;
    }
    std::size_t last = lines.size() - pattern.size();
    std::size_t search_start = eof ? last : start;
    auto pass = [&](auto same) -> std::optional<std::size_t> {
        for (std::size_t index = search_start; index <= last; ++index) {
            bool ok = true;
            for (std::size_t offset = 0; offset < pattern.size() && ok; ++offset) {
                ok = same(lines[index + offset], pattern[offset]);
            }
            if (ok) {
                return index;
            }
        }
        return std::nullopt;
    };
    if (auto found = pass([](const std::string &a, const std::string &b) { return a == b; })) {
        return found;
    }
    if (auto found = pass([](const std::string &a, const std::string &b) { return trim_end(a) == trim_end(b); })) {
        return found;
    }
    if (auto found = pass([](const std::string &a, const std::string &b) { return trim(a) == trim(b); })) {
        return found;
    }
    return pass([](const std::string &a, const std::string &b) { return normalised(a) == normalised(b); });
}

// --- Updating (file_update.rs, NormalizeToLf) -----------------------------

struct Replacement {
    std::size_t start;
    std::size_t old_length;
    std::vector<std::string> new_lines;
};

std::optional<std::string> compute_replacements(const std::vector<std::string> &original,
                                                const std::string &path, const std::vector<Chunk> &chunks,
                                                std::vector<Replacement> &replacements) {
    std::size_t line_index = 0;
    for (const Chunk &chunk : chunks) {
        if (chunk.change_context) {
            std::optional<std::size_t> found = seek_sequence(original, {*chunk.change_context}, line_index, false);
            if (!found) {
                return "Failed to find context '" + *chunk.change_context + "' in " + path;
            }
            line_index = *found + 1;
        }
        if (chunk.old_lines.empty()) {
            std::size_t insertion =
                !original.empty() && original.back().empty() ? original.size() - 1 : original.size();
            replacements.push_back({insertion, 0, chunk.new_lines});
            continue;
        }
        std::vector<std::string> pattern = chunk.old_lines;
        std::vector<std::string> new_slice = chunk.new_lines;
        std::optional<std::size_t> found = seek_sequence(original, pattern, line_index, chunk.is_end_of_file);
        if (!found && pattern.back().empty()) {
            pattern.pop_back();
            if (!new_slice.empty() && new_slice.back().empty()) {
                new_slice.pop_back();
            }
            found = seek_sequence(original, pattern, line_index, chunk.is_end_of_file);
        }
        if (!found) {
            return "Failed to find expected lines in " + path + ":\n" + join(chunk.old_lines, "\n");
        }
        replacements.push_back({*found, pattern.size(), std::move(new_slice)});
        line_index = *found + pattern.size();
    }
    std::stable_sort(replacements.begin(), replacements.end(),
                     [](const Replacement &a, const Replacement &b) { return a.start < b.start; });
    return std::nullopt;
}

std::optional<std::string> derive_new_contents(const std::string &original_contents, const std::string &path,
                                               const std::vector<Chunk> &chunks, std::string &contents) {
    std::vector<std::string> lines = split_newlines(original_contents);
    if (!lines.empty() && lines.back().empty()) {
        lines.pop_back();
    }
    std::vector<Replacement> replacements;
    if (std::optional<std::string> error = compute_replacements(lines, path, chunks, replacements)) {
        return error;
    }
    for (auto it = replacements.rbegin(); it != replacements.rend(); ++it) {
        for (std::size_t count = 0; count < it->old_length; ++count) {
            if (it->start < lines.size()) {
                lines.erase(lines.begin() + static_cast<std::ptrdiff_t>(it->start));
            }
        }
        std::size_t at = std::min(it->start, lines.size());
        lines.insert(lines.begin() + static_cast<std::ptrdiff_t>(at), it->new_lines.begin(), it->new_lines.end());
    }
    if (lines.empty() || !lines.back().empty()) {
        lines.push_back("");
    }
    contents = join(lines, "\n");
    return std::nullopt;
}

}  // namespace

PatchOutcome apply_patch_text(const std::string &patch, const PatchFiles &files) {
    PatchOutcome outcome;
    auto failed = [&outcome](const std::string &error) {
        outcome.report = "apply_patch verification failed: " + error;
        return outcome;
    };
    std::vector<Hunk> hunks;
    if (std::optional<ParseError> error = parse(patch, hunks)) {
        return failed(error->message);
    }

    // Verify: every target once, every file read and every update matched.
    struct Change {
        const Hunk *hunk;
        std::string contents;
    };
    std::vector<Change> changes;
    std::set<std::string> targets;
    for (const Hunk &hunk : hunks) {
        std::string full = files.resolve(hunk.path);
        if (!targets.insert(full).second) {
            return failed("invalid patch: multiple operations target " + full);
        }
        std::string error;
        if (hunk.kind == Hunk::Kind::Add) {
            changes.push_back({&hunk, hunk.contents});
        } else if (hunk.kind == Hunk::Kind::Delete) {
            if (!files.read(hunk.path, error)) {
                return failed("Failed to read " + full + ": " + error);
            }
            changes.push_back({&hunk, ""});
        } else {
            std::optional<std::string> original = files.read(hunk.path, error);
            if (!original) {
                return failed("Failed to read file to update " + full + ": " + error);
            }
            std::string contents;
            if (std::optional<std::string> mismatch = derive_new_contents(*original, full, hunk.chunks, contents)) {
                return failed(*mismatch);
            }
            changes.push_back({&hunk, std::move(contents)});
        }
    }

    // Apply, in order, and summarize as Codex prints it: added, then
    // modified, then deleted, each path spelled as the patch spelled it.
    std::vector<std::string> added;
    std::vector<std::string> modified;
    std::vector<std::string> deleted;
    for (const Change &change : changes) {
        const Hunk &hunk = *change.hunk;
        std::string error;
        if (hunk.kind == Hunk::Kind::Add) {
            if (!(error = files.write(hunk.path, change.contents)).empty()) {
                outcome.report = "Failed to write file " + files.resolve(hunk.path) + ": " + error;
                return outcome;
            }
            added.push_back(hunk.path);
        } else if (hunk.kind == Hunk::Kind::Delete) {
            if (!(error = files.remove(hunk.path)).empty()) {
                outcome.report = "Failed to delete file " + files.resolve(hunk.path) + ": " + error;
                return outcome;
            }
            deleted.push_back(hunk.path);
        } else if (hunk.move_path) {
            if (!(error = files.write(*hunk.move_path, change.contents)).empty()) {
                outcome.report = "Failed to write file " + files.resolve(*hunk.move_path) + ": " + error;
                return outcome;
            }
            if (!(error = files.remove(hunk.path)).empty()) {
                outcome.report = "Failed to remove original " + files.resolve(hunk.path) + ": " + error;
                return outcome;
            }
            modified.push_back(*hunk.move_path);
        } else {
            if (!(error = files.write(hunk.path, change.contents)).empty()) {
                outcome.report = "Failed to write file " + files.resolve(hunk.path) + ": " + error;
                return outcome;
            }
            modified.push_back(hunk.path);
        }
    }
    std::string report = "Success. Updated the following files:\n";
    for (const std::string &path : added) {
        report += "A " + path + "\n";
    }
    for (const std::string &path : modified) {
        report += "M " + path + "\n";
    }
    for (const std::string &path : deleted) {
        report += "D " + path + "\n";
    }
    outcome.ok = true;
    outcome.report = report;
    return outcome;
}

std::vector<std::string> patch_paths(const std::string &patch) {
    std::vector<std::string> paths;
    for (const std::string &line : rust_lines(patch)) {
        std::string stripped = trim(line);
        for (const std::string *marker : {&add_marker, &delete_marker, &update_marker}) {
            if (starts_with(stripped, *marker)) {
                paths.push_back(stripped.substr(marker->size()));
            }
        }
    }
    return paths;
}

}  // namespace harmony
