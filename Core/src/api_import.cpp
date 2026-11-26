// Bringing in a ChatGPT data export: its conversations with their branches,
// the files people sent in them, and the rest of its library.
//
// The export is a zip of many gigabytes, so nothing is unpacked whole. The
// system's unzip lists it and streams one entry at a time: each
// `conversations-NNN.json` is cut into conversations converted one by one, and
// each file goes straight into the store.
//
// What the export holds, as of September 2026:
//   conversations-NNN.json   arrays of conversations. Each has a `mapping` of
//                            nodes {id, message, parent}; children are only
//                            known through `parent`. The root has no message.
//                            Messages are user or assistant only, with content
//                            types text, multimodal_text, thoughts and
//                            reasoning_recap.
//   file-XXX.dat, file_XXX.dat   every file, named by its id alone
//   library_files.json       the library: each file's name, type, time, and
//                            the conversation and message it came from
//   conversation_asset_file_names.json   names of files the library lacks
//
// Ids come from the export or are derived from it, so running the import
// again only adds what is missing.

#include <fcntl.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <cstdio>
#include <ctime>
#include <fstream>
#include <functional>
#include <iostream>
#include <sstream>
#include <thread>

#include "api_internal.h"

extern char **environ;

namespace harmony {
namespace {

// Archives (and installers, which are archives too) above this are left out,
// as is any file above `file_limit`.
constexpr std::uint64_t archive_limit = 48ull * 1024 * 1024;
constexpr std::uint64_t file_limit = 512ull * 1024 * 1024;

struct ZipEntry {
    std::string name;
    std::uint64_t size = 0;
};

// Runs `argv` and hands its output to `sink` as it comes. Answers whether it
// ran to a clean exit and the sink took everything.
bool run_streaming(const std::vector<std::string> &argv,
                   const std::function<bool(const char *, std::size_t)> &sink) {
    int pipe_fds[2];
    if (::pipe(pipe_fds) != 0) {
        return false;
    }
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_adddup2(&actions, pipe_fds[1], STDOUT_FILENO);
    posix_spawn_file_actions_addclose(&actions, pipe_fds[0]);
    posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    std::vector<char *> args;
    for (const std::string &arg : argv) {
        args.push_back(const_cast<char *>(arg.c_str()));
    }
    args.push_back(nullptr);
    pid_t pid = 0;
    int spawned = posix_spawnp(&pid, args[0], &actions, nullptr, args.data(), environ);
    posix_spawn_file_actions_destroy(&actions);
    ::close(pipe_fds[1]);
    if (spawned != 0) {
        ::close(pipe_fds[0]);
        return false;
    }
    bool taken = true;
    std::vector<char> buffer(1 << 20);
    for (;;) {
        ssize_t count = ::read(pipe_fds[0], buffer.data(), buffer.size());
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            break;
        }
        if (taken && !sink(buffer.data(), static_cast<std::size_t>(count))) {
            taken = false;
        }
    }
    ::close(pipe_fds[0]);
    int status = 0;
    while (::waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
    return taken && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

// Every entry of the zip with its unpacked size, from `zipinfo -l`.
std::vector<ZipEntry> zip_entries(const std::string &zip) {
    std::string listing;
    run_streaming({"unzip", "-Z", "-l", zip}, [&](const char *data, std::size_t size) {
        listing.append(data, size);
        return true;
    });
    std::vector<ZipEntry> entries;
    std::istringstream lines(listing);
    std::string line;
    while (std::getline(lines, line)) {
        // perms version os size type csize method date time name
        std::istringstream fields(line);
        std::string perms, version, os, size, type, csize, method, date, time;
        if (!(fields >> perms >> version >> os >> size >> type >> csize >> method >> date >> time) ||
            perms.size() != 10 || size.find_first_not_of("0123456789") != std::string::npos) {
            continue;
        }
        std::string name;
        std::getline(fields, name);
        name.erase(0, name.find_first_not_of(' '));
        if (name.empty() || name.back() == '/') {
            continue;
        }
        entries.push_back({name, std::stoull(size)});
    }
    return entries;
}

// unzip reads entry names as wildcards; this makes one match only itself.
std::string zip_pattern(const std::string &name) {
    std::string out;
    for (char c : name) {
        if (c == '[' || c == ']' || c == '*' || c == '?' || c == '\\') {
            out += '\\';
        }
        out += c;
    }
    return out;
}

bool zip_read(const std::string &zip, const std::string &name,
              const std::function<bool(const char *, std::size_t)> &sink) {
    return run_streaming({"unzip", "-p", "-q", zip, zip_pattern(name)}, sink);
}

json zip_json(const std::string &zip, const std::string &name) {
    std::string body;
    zip_read(zip, name, [&](const char *data, std::size_t size) {
        body.append(data, size);
        return true;
    });
    return json::parse(body, nullptr, false);
}

// Cuts each element out of a streamed top-level JSON array, holding one
// element at a time.
class ArraySplitter {
public:
    explicit ArraySplitter(std::function<void(const std::string &)> element)
        : element_(std::move(element)) {}

    bool feed(const char *data, std::size_t size) {
        for (std::size_t index = 0; index < size; ++index) {
            char c = data[index];
            if (depth_ >= 2) {
                current_ += c;
            }
            if (in_string_) {
                if (escaped_) {
                    escaped_ = false;
                } else if (c == '\\') {
                    escaped_ = true;
                } else if (c == '"') {
                    in_string_ = false;
                }
                continue;
            }
            if (c == '"') {
                in_string_ = true;
            } else if (c == '{' || c == '[') {
                if (++depth_ == 2) {
                    current_.assign(1, c);
                }
            } else if ((c == '}' || c == ']') && --depth_ == 1) {
                element_(current_);
                current_.clear();
            }
        }
        return true;
    }

private:
    std::function<void(const std::string &)> element_;
    std::string current_;
    int depth_ = 0;
    bool in_string_ = false;
    bool escaped_ = false;
};

std::uint64_t fnv(const std::string &text, std::uint64_t seed) {
    std::uint64_t hash = seed;
    for (unsigned char c : text) {
        hash ^= c;
        hash *= 1099511628211ull;
    }
    return hash;
}

// A UUID-shaped id that is always the same for the same seed.
std::string stable_id(const std::string &seed) {
    char text[40];
    std::uint64_t high = fnv(seed, 14695981039346656037ull);
    std::uint64_t low = fnv(seed + "#", 0x9e3779b97f4a7c15ull);
    std::snprintf(text, sizeof text, "%08llx-%04llx-5%03llx-%04llx-%012llx",
                  static_cast<unsigned long long>(high >> 32),
                  static_cast<unsigned long long>((high >> 16) & 0xffff),
                  static_cast<unsigned long long>(high & 0xfff),
                  static_cast<unsigned long long>(((low >> 48) & 0x3fff) | 0x8000),
                  static_cast<unsigned long long>(low & 0xffffffffffffull));
    return text;
}

bool uuid_shaped(const std::string &id) {
    return id.size() == 36 && store_valid_id(id);
}

std::string lower(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}

bool ends_with(const std::string &text, const std::string &end) {
    return text.size() >= end.size() && text.compare(text.size() - end.size(), end.size(), end) == 0;
}

std::string extension(const std::string &name) {
    std::size_t dot = name.rfind('.');
    return dot == std::string::npos ? "" : lower(name.substr(dot + 1));
}

std::string mime_for(const std::string &name) {
    static const std::map<std::string, std::string> types = {
        {"png", "image/png"},        {"jpg", "image/jpeg"},        {"jpeg", "image/jpeg"},
        {"webp", "image/webp"},      {"gif", "image/gif"},         {"heic", "image/heic"},
        {"svg", "image/svg+xml"},    {"pdf", "application/pdf"},   {"txt", "text/plain"},
        {"md", "text/markdown"},     {"csv", "text/csv"},          {"json", "application/json"},
        {"html", "text/html"},       {"py", "text/x-python"},      {"yaml", "application/yaml"},
        {"mp3", "audio/mpeg"},       {"m4a", "audio/mp4"},         {"wav", "audio/wav"},
        {"mp4", "video/mp4"},        {"mov", "video/quicktime"},   {"zip", "application/zip"},
    };
    auto found = types.find(extension(name));
    return found == types.end() ? "application/octet-stream" : found->second;
}

// The file id an asset pointer or attachment names, as the export spells it in
// its file names: "sediment://file_00ab" -> "file_00ab".
std::string file_key(const std::string &text) {
    std::size_t at = text.find("://");
    std::string rest = at == std::string::npos ? text : text.substr(at + 3);
    if (rest.rfind("file-", 0) != 0 && rest.rfind("file_", 0) != 0) {
        return "";
    }
    std::size_t end = 5;
    while (end < rest.size() && std::isalnum(static_cast<unsigned char>(rest[end]))) {
        ++end;
    }
    return end > 5 ? rest.substr(0, end) : "";
}

bool archive_name(const std::string &name) {
    std::string lowered = lower(name);
    for (const char *type : {".zip", ".tar", ".gz", ".tgz", ".xz", ".bz2", ".7z", ".rar", ".ipa", ".exe",
                             ".dmg", ".iso", ".pkg", ".apk"}) {
        if (ends_with(lowered, type) || lowered.find(std::string(type) + ".part") != std::string::npos) {
            return true;
        }
    }
    return false;
}

// "2026-09-25T22:05:09.692737+00:00" as milliseconds; the export writes UTC.
std::int64_t iso_milliseconds(const std::string &text) {
    std::tm when{};
    if (std::sscanf(text.c_str(), "%4d-%2d-%2dT%2d:%2d:%2d", &when.tm_year, &when.tm_mon, &when.tm_mday,
                    &when.tm_hour, &when.tm_min, &when.tm_sec) != 6) {
        return 0;
    }
    when.tm_year -= 1900;
    when.tm_mon -= 1;
    return static_cast<std::int64_t>(timegm(&when)) * 1000;
}

std::int64_t milliseconds(const json &value) {
    return value.is_number() ? static_cast<std::int64_t>(value.get<double>() * 1000) : 0;
}

std::string text_of(const json &value, const char *key) {
    return value.is_object() && value.contains(key) && value[key].is_string() ? value[key].get<std::string>() : "";
}

// ChatGPT marks up replies with private-use characters only its app draws:
//   U+E200 kind U+E202 argument (U+E202 argument)* U+E201   a citation or widget
//   U+E203 ... U+E204                                       a cited span
//   U+E206                                                  the end of a cited run
// Sources, carousels and widgets go; entities and links keep their words.
std::string readable_reply(const std::string &text) {
    const std::string open = "\xee\x88\x80", close = "\xee\x88\x81", separator = "\xee\x88\x82";
    const std::string span_open = "\xee\x88\x83", span_close = "\xee\x88\x84", run_end = "\xee\x88\x86";
    std::string out;
    out.reserve(text.size());
    std::size_t at = 0;
    while (at < text.size()) {
        if (text.compare(at, span_open.size(), span_open) == 0 || text.compare(at, span_close.size(), span_close) == 0 ||
            text.compare(at, run_end.size(), run_end) == 0) {
            at += 3;
            continue;
        }
        if (text.compare(at, open.size(), open) != 0) {
            out += text[at++];
            continue;
        }
        std::size_t end = text.find(close, at);
        if (end == std::string::npos) {
            out += text[at++];
            continue;
        }
        std::vector<std::string> fields;
        std::string inner = text.substr(at + 3, end - at - 3);
        for (std::size_t from = 0;;) {
            std::size_t next = inner.find(separator, from);
            fields.push_back(inner.substr(from, next == std::string::npos ? std::string::npos : next - from));
            if (next == std::string::npos) {
                break;
            }
            from = next + separator.size();
        }
        at = end + close.size();
        const std::string &kind = fields[0];
        std::string words;
        if ((kind == "entity" || kind == "product_entity" || kind == "entity_metadata") && fields.size() > 1) {
            json args = json::parse(fields[1], nullptr, false);
            std::size_t index = kind == "entity_metadata" ? 2 : 1;
            if (args.is_array() && args.size() > index && args[index].is_string()) {
                words = args[index].get<std::string>();
            }
        } else if (kind == "url" && fields.size() > 2) {
            words = "[" + fields[1] + "](" + fields[2] + ")";
        }
        if (words.empty()) {
            // Drop the space that stood before a removed citation.
            while (!out.empty() && out.back() == ' ' && (at >= text.size() || text[at] == '\n' || text[at] == ' ')) {
                out.pop_back();
            }
        }
        out += words;
    }
    return out;
}

// One file of the library, as library_files.json describes it.
struct LibraryFile {
    std::string name;
    std::string mime;
    std::string thread;
    std::string message;
    std::int64_t created = 0;
    bool generated = false;
};

struct ImportCounts {
    int conversations = 0;
    int existing = 0;
    int restamped = 0;
    int messages = 0;
    int files = 0;
    int skipped_files = 0;
    std::int64_t skipped_bytes = 0;
    int failed = 0;
};

Kten import_record(const std::string &status, const ImportCounts &counts, const std::string &error,
                   const std::string &zip) {
    return Kten::object("Import")
        .set("status", status)
        .set("zip", zip)
        .set("conversations", counts.conversations)
        .set("existing", counts.existing)
        .set("restamped", counts.restamped)
        .set("messages", counts.messages)
        .set("files", counts.files)
        .set("skipped_files", counts.skipped_files)
        .set("skipped_bytes", counts.skipped_bytes)
        .set("failed", counts.failed)
        .set("error", error)
        .set("updated", store_now());
}

json import_json(const Kten &record) {
    return {{"status", record.text_or("status")},
            {"zip", record.text_or("zip")},
            {"conversations", record.int_or("conversations")},
            {"existing", record.int_or("existing")},
            {"restamped", record.int_or("restamped")},
            {"messages", record.int_or("messages")},
            {"files", record.int_or("files")},
            {"skippedFiles", record.int_or("skipped_files")},
            {"skippedBytes", record.int_or("skipped_bytes")},
            {"failed", record.int_or("failed")},
            {"error", record.text_or("error")},
            {"updatedAt", record.int_or("updated")}};
}

class ChatGptImport {
public:
    // A `limit` above zero stops after that many new conversations and leaves
    // the rest of the library, to look over a first batch.
    ChatGptImport(ApiContext &context, std::string zip, int limit)
        : context_(context), zip_(std::move(zip)), limit_(limit) {}

    void run();

private:
    void load_library();
    std::string name_of(const std::string &key) const;
    bool wanted(const std::string &key) const;
    std::optional<Attachment> store_file(const std::string &key, const std::string &conversation,
                                         const std::string &workspace, const std::string &message,
                                         std::int64_t created);
    std::string project_for(const json &conversation);
    void convert(const json &conversation);
    void report(const std::string &status, const std::string &error = "");

    ApiContext &context_;
    std::string zip_;
    int limit_ = 0;
    std::vector<ZipEntry> entries_;
    // A file's key ("file_00ab") to its entry in the zip.
    std::map<std::string, const ZipEntry *> files_;
    std::map<std::string, LibraryFile> library_;
    std::map<std::string, std::string> asset_names_;
    // Pictures ChatGPT made, by the conversation they were made in.
    std::map<std::string, std::vector<std::string>> generated_;
    // Where each imported ChatGPT message ended up: node -> {conversation, message, workspace}.
    std::map<std::string, std::array<std::string, 3>> placed_;
    std::set<std::string> stored_;
    std::map<std::string, std::string> projects_;
    std::string local_;
    ImportCounts counts_;
    std::int64_t exported_at_ = 0;
    std::int64_t reported_at_ = 0;
};

void ChatGptImport::report(const std::string &status, const std::string &error) {
    std::int64_t now = store_now();
    if (status == "running" && now - reported_at_ < 2000) {
        return;
    }
    reported_at_ = now;
    context_.store.set_setting("import.chatgpt", import_record(status, counts_, error, zip_));
}

void ChatGptImport::load_library() {
    json library = zip_json(zip_, "library_files.json");
    if (library.is_array()) {
        for (const json &item : library) {
            std::string key = file_key(text_of(item, "file_id"));
            if (key.empty() || item.value("deleted_at", json()).is_string()) {
                continue;
            }
            LibraryFile file;
            file.name = text_of(item, "file_name");
            file.mime = text_of(item, "mime_type");
            file.thread = text_of(item, "origination_thread_id");
            if (file.thread.empty()) {
                file.thread = text_of(item, "initiating_conversation_id");
            }
            file.message = text_of(item, "origination_message_id");
            file.created = iso_milliseconds(text_of(item, "created_at"));
            file.generated = item.value("image_gen_generation_id", json()).is_string() ||
                             text_of(item, "library_artifact_type") == "image_gen";
            if (file.generated && !file.thread.empty()) {
                generated_[file.thread].push_back(key);
            }
            library_[key] = std::move(file);
        }
    }
    json names = zip_json(zip_, "conversation_asset_file_names.json");
    if (names.is_object()) {
        for (auto it = names.begin(); it != names.end(); ++it) {
            if (it.value().is_string()) {
                asset_names_[file_key(it.key())] = it.value().get<std::string>();
            }
        }
    }
}

std::string ChatGptImport::name_of(const std::string &key) const {
    auto listed = library_.find(key);
    if (listed != library_.end() && !listed->second.name.empty()) {
        return listed->second.name;
    }
    auto named = asset_names_.find(key);
    return named != asset_names_.end() && !named->second.empty() ? named->second : key;
}

// Everything but empty files, archives too large to be worth keeping (old
// exports, toolchains, installers), and anything enormous.
bool ChatGptImport::wanted(const std::string &key) const {
    auto entry = files_.find(key);
    if (entry == files_.end() || entry->second->size == 0) {
        return false;
    }
    std::uint64_t size = entry->second->size;
    return size <= file_limit && !(archive_name(name_of(key)) && size > archive_limit);
}

std::optional<Attachment> ChatGptImport::store_file(const std::string &key, const std::string &conversation,
                                                    const std::string &workspace, const std::string &message,
                                                    std::int64_t created) {
    if (!wanted(key)) {
        return std::nullopt;
    }
    const ZipEntry &entry = *files_.at(key);
    Attachment attachment;
    attachment.id = stable_id("chatgpt-file:" + key);
    attachment.filename = name_of(key);
    auto listed = library_.find(key);
    attachment.mime = listed != library_.end() && !listed->second.mime.empty() ? listed->second.mime
                                                                               : mime_for(attachment.filename);
    attachment.size = static_cast<long long>(entry.size);
    Store &store = context_.store;
    if (stored_.count(key) || store.setting("file." + attachment.id)) {
        stored_.insert(key);
        return attachment;
    }
    std::string path = store.files_directory() + "/" + attachment.id;
    std::string partial = path + ".partial";
    std::ofstream out(partial, std::ios::binary);
    bool read = zip_read(zip_, entry.name, [&](const char *data, std::size_t size) {
        out.write(data, static_cast<std::streamsize>(size));
        return static_cast<bool>(out);
    });
    out.close();
    if (!read || !out || std::rename(partial.c_str(), path.c_str()) != 0) {
        std::remove(partial.c_str());
        ++counts_.failed;
        return std::nullopt;
    }
    if (created <= 0 && listed != library_.end()) {
        created = listed->second.created;
    }
    store.set_setting("file." + attachment.id, Kten::object("File")
                                                   .set("filename", attachment.filename)
                                                   .set("mime", attachment.mime)
                                                   .set("size", static_cast<std::int64_t>(attachment.size))
                                                   .set("created", created > 0 ? created : exported_at_)
                                                   .set("conversation", conversation)
                                                   .set("workspace", workspace)
                                                   .set("message", message)
                                                   .set("source", "chatgpt"));
    stored_.insert(key);
    ++counts_.files;
    return attachment;
}

// Chats from a ChatGPT project share a Harmony project. The export leaves out
// project names, so each is named after its first chat until renamed.
std::string ChatGptImport::project_for(const json &conversation) {
    std::string template_id = text_of(conversation, "conversation_template_id");
    if (template_id.rfind("g-p-", 0) != 0) {
        return local_;
    }
    auto found = projects_.find(template_id);
    if (found != projects_.end()) {
        return found->second;
    }
    std::string key = "import.chatgpt.project." + template_id;
    std::optional<Kten> known = context_.store.setting(key);
    std::string id = known ? known->text_or("id") : "";
    if (id.empty() || !context_.store.project(id)) {
        std::string title = text_of(conversation, "title");
        std::optional<Project> created =
            context_.store.create_project("ChatGPT: " + (title.empty() ? std::string("project") : title), "");
        if (!created) {
            return local_;
        }
        id = created->id;
        context_.store.set_setting(key, Kten::object("Imported").set("id", id));
    }
    projects_[template_id] = id;
    return id;
}

// One conversation: its shown messages with the tree's branches kept, each
// reply's thinking and text folded into one message where nothing branches
// between them.
void ChatGptImport::convert(const json &source) {
    if (!source.is_object() || !source.contains("mapping") || !source["mapping"].is_object()) {
        ++counts_.failed;
        return;
    }
    std::string source_id = text_of(source, "conversation_id");
    if (source_id.empty()) {
        source_id = text_of(source, "id");
    }
    Conversation conversation;
    conversation.id = uuid_shaped(source_id) ? source_id : stable_id("chatgpt:" + source_id);
    // A conversation last changed with its newest message. ChatGPT's own
    // update_time also moves on renames, shares and archiving.
    std::int64_t source_created = milliseconds(source.value("create_time", json()));
    std::int64_t source_updated = milliseconds(source.value("update_time", json()));
    std::int64_t newest = 0;
    for (auto it = source["mapping"].begin(); it != source["mapping"].end(); ++it) {
        const json &message = it.value().value("message", json());
        if (message.is_object()) {
            newest = std::max(newest, milliseconds(message.value("create_time", json())));
        }
    }
    std::int64_t updated = std::max(source_created, newest > 0 ? newest : source_updated);
    if (std::optional<Conversation> existing = context_.store.conversation(conversation.id)) {
        // Brought in before with ChatGPT's times: correct them, unless the
        // chat has moved on here since.
        if (existing->updated == std::max(source_created, source_updated) &&
            (existing->updated != updated || existing->created != source_created)) {
            context_.store.restamp_conversation(existing->id, source_created, updated);
            ++counts_.restamped;
        }
        ++counts_.existing;
        return;
    }
    if (limit_ > 0 && counts_.conversations >= limit_) {
        return;
    }
    conversation.project = project_for(source);
    conversation.title = text_of(source, "title");
    if (conversation.title.empty()) {
        conversation.title = "Untitled chat";
    }
    conversation.created = source_created;
    conversation.updated = updated;
    conversation.read_at = conversation.last_reply_at = conversation.updated;
    if (source.value("is_archived", false)) {
        conversation.archived_at = conversation.updated;
    }
    if (source.value("pinned_time", json()).is_number()) {
        conversation.pinned_at = milliseconds(source["pinned_time"]);
    } else if (source.value("is_starred", json()).is_boolean() && source["is_starred"].get<bool>()) {
        conversation.pinned_at = conversation.updated;
    }

    struct Node {
        std::string parent;
        std::vector<std::string> children;
        Message converted;
        std::vector<std::string> files;
        bool shown = false;
        std::int64_t created = 0;
        std::string model;
    };
    std::map<std::string, Node> nodes;
    const json &mapping = source["mapping"];
    for (auto it = mapping.begin(); it != mapping.end(); ++it) {
        Node &node = nodes[it.key()];
        node.parent = text_of(it.value(), "parent");
        const json &message = it.value().value("message", json());
        if (!message.is_object()) {
            continue;
        }
        std::string role = text_of(message.value("author", json::object()), "role");
        const json metadata = message.value("metadata", json::object());
        const json content = message.value("content", json::object());
        std::string type = text_of(content, "content_type");
        node.created = milliseconds(message.value("create_time", json()));
        node.model = text_of(metadata, "model_slug");
        if (metadata.value("is_visually_hidden_from_conversation", false) || (role != "user" && role != "assistant")) {
            continue;
        }
        std::string text;
        if (content.contains("parts") && content["parts"].is_array()) {
            for (const json &part : content["parts"]) {
                std::string piece;
                if (part.is_string()) {
                    piece = part.get<std::string>();
                } else if (text_of(part, "content_type") == "audio_transcription") {
                    piece = text_of(part, "text");
                    piece.erase(0, piece.find_first_not_of(' '));
                } else if (text_of(part, "content_type") == "image_asset_pointer") {
                    std::string key = file_key(text_of(part, "asset_pointer"));
                    if (!key.empty()) {
                        node.files.push_back(key);
                    }
                }
                if (!piece.empty()) {
                    text += (text.empty() ? "" : "\n\n") + piece;
                }
            }
        }
        if (role == "user") {
            if (metadata.contains("attachments") && metadata["attachments"].is_array()) {
                for (const json &attachment : metadata["attachments"]) {
                    std::string key = file_key(text_of(attachment, "id"));
                    if (!key.empty() && std::find(node.files.begin(), node.files.end(), key) == node.files.end()) {
                        node.files.push_back(key);
                    }
                }
            }
            node.converted.role = Role::User;
            node.converted.content = text;
            node.shown = !text.empty() || !node.files.empty();
            continue;
        }
        node.converted.role = Role::Assistant;
        if (type == "thoughts" && content.contains("thoughts") && content["thoughts"].is_array()) {
            std::string thinking;
            for (const json &thought : content["thoughts"]) {
                std::string summary = text_of(thought, "summary");
                std::string body = text_of(thought, "content");
                if (body.empty()) {
                    continue;
                }
                std::string piece = summary.empty() ? body : "**" + summary + "**\n\n" + body;
                thinking += (thinking.empty() ? "" : "\n\n") + piece;
            }
            if (!thinking.empty()) {
                Output reason;
                reason.kind = Output::Kind::Reason;
                reason.text = thinking;
                node.converted.outputs.push_back(reason);
            }
        } else if (type == "text" || type == "multimodal_text") {
            text = readable_reply(text);
            if (!text.empty()) {
                Output output;
                output.text = text;
                node.converted.outputs.push_back(output);
            }
        }
        node.shown = !node.converted.outputs.empty() || !node.files.empty();
    }
    std::vector<std::string> roots;
    for (auto &[id, node] : nodes) {
        auto parent = node.parent.empty() ? nodes.end() : nodes.find(node.parent);
        if (parent == nodes.end()) {
            roots.push_back(id);
        } else {
            parent->second.children.push_back(id);
        }
    }
    auto older = [&](const std::string &a, const std::string &b) { return nodes[a].created < nodes[b].created; };
    for (auto &[id, node] : nodes) {
        std::stable_sort(node.children.begin(), node.children.end(), older);
    }

    // Walk parents before children, noting each node's nearest shown ancestor.
    std::vector<std::string> order;
    std::map<std::string, std::string> shown_parent;
    std::map<std::string, int> shown_children;
    std::vector<std::pair<std::string, std::string>> stack;  // node, nearest shown above it
    for (auto root = roots.rbegin(); root != roots.rend(); ++root) {
        stack.emplace_back(*root, "");
    }
    std::set<std::string> seen;
    while (!stack.empty()) {
        auto [id, above] = stack.back();
        stack.pop_back();
        if (!seen.insert(id).second) {
            continue;
        }
        Node &node = nodes[id];
        if (node.shown) {
            order.push_back(id);
            shown_parent[id] = above;
            ++shown_children[above];
        }
        std::string next_above = node.shown ? id : above;
        for (auto child = node.children.rbegin(); child != node.children.rend(); ++child) {
            stack.emplace_back(*child, next_above);
        }
    }

    std::vector<StoredMessage> messages;
    std::map<std::string, std::size_t> placed;
    std::set<std::string> taken;
    for (const std::string &id : order) {
        Node &node = nodes[id];
        const std::string &parent = shown_parent[id];
        auto parent_at = parent.empty() ? placed.end() : placed.find(parent);
        if (node.converted.role == Role::Assistant && parent_at != placed.end() &&
            messages[parent_at->second].message.role == Role::Assistant && shown_children[parent] == 1) {
            StoredMessage &joined = messages[parent_at->second];
            for (Output &output : node.converted.outputs) {
                joined.message.outputs.push_back(std::move(output));
            }
            if (!node.model.empty()) {
                joined.model = node.model;
            }
            placed[id] = parent_at->second;
            continue;
        }
        StoredMessage stored;
        stored.id = uuid_shaped(id) && !taken.count(id) ? id : stable_id(conversation.id + ":" + id);
        taken.insert(stored.id);
        stored.parent = parent_at == placed.end() ? "" : messages[parent_at->second].id;
        stored.created = node.created > 0 ? node.created
                                          : (messages.empty() ? conversation.created : messages.back().created);
        stored.model = node.model;
        stored.message = std::move(node.converted);
        placed[id] = messages.size();
        messages.push_back(std::move(stored));
    }
    if (messages.empty()) {
        return;
    }

    // The files people sent, on the messages that carried them.
    auto add_file = [&](StoredMessage &stored, const std::string &key) {
        std::optional<Attachment> attachment =
            store_file(key, conversation.id, conversation.project, stored.id, stored.created);
        if (!attachment) {
            return;
        }
        for (const Attachment &existing : stored.message.attachments) {
            if (existing.id == attachment->id) {
                return;
            }
        }
        stored.message.attachments.push_back(*attachment);
    };
    for (const std::string &id : order) {
        for (const std::string &key : nodes[id].files) {
            add_file(messages[placed[id]], key);
        }
    }
    // Pictures ChatGPT made go on the first reply written after them.
    auto made = generated_.find(source_id);
    if (made != generated_.end()) {
        for (const std::string &key : made->second) {
            auto listed = library_.find(key);
            std::int64_t at = listed != library_.end() ? listed->second.created : 0;
            StoredMessage *target = nullptr;
            for (StoredMessage &stored : messages) {
                if (stored.message.role == Role::Assistant &&
                    (!target || (stored.created >= at && (target->created < at || stored.created < target->created)))) {
                    target = &stored;
                }
            }
            if (target) {
                add_file(*target, key);
            }
        }
    }

    std::string current = text_of(source, "current_node");
    std::string leaf;
    for (std::string at = current; !at.empty() && leaf.empty();) {
        auto found = placed.find(at);
        if (found != placed.end()) {
            leaf = messages[found->second].id;
        } else {
            auto node = nodes.find(at);
            at = node == nodes.end() ? "" : node->second.parent;
        }
    }
    conversation.leaf = leaf.empty() ? messages.back().id : leaf;
    if (!context_.store.import_conversation(conversation, messages)) {
        ++counts_.failed;
        return;
    }
    for (const auto &[node, index] : placed) {
        placed_[node] = {conversation.id, messages[index].id, conversation.project};
    }
    ++counts_.conversations;
    counts_.messages += static_cast<int>(messages.size());
    report("running");
}

void ChatGptImport::run() {
    entries_ = zip_entries(zip_);
    if (entries_.empty()) {
        report("failed", "Cannot read the export. Is the download finished?");
        return;
    }
    // The export's name carries when it was made: ...-2026-09-25-22-51-58-....
    std::string base = zip_.substr(zip_.rfind('/') == std::string::npos ? 0 : zip_.rfind('/') + 1);
    for (std::size_t at = 0; at + 19 <= base.size() && exported_at_ == 0; ++at) {
        std::string stamp = base.substr(at, 19);
        stamp[10] = 'T';
        stamp[13] = ':';
        stamp[16] = ':';
        exported_at_ = std::isdigit(static_cast<unsigned char>(base[at])) ? iso_milliseconds(stamp) : 0;
    }
    if (exported_at_ == 0) {
        exported_at_ = store_now();
    }
    for (const ZipEntry &entry : entries_) {
        if (entry.name.find('/') == std::string::npos && ends_with(entry.name, ".dat")) {
            files_[file_key(entry.name)] = &entry;
        }
    }
    load_library();
    local_ = local_project(context_.store);
    if (local_.empty()) {
        report("failed", "Cannot find the Local workspace.");
        return;
    }
    report("running");

    for (const ZipEntry &entry : entries_) {
        if (entry.name.rfind("conversations", 0) != 0 || !ends_with(entry.name, ".json")) {
            continue;
        }
        ArraySplitter splitter([&](const std::string &element) {
            json conversation = json::parse(element, nullptr, false);
            if (conversation.is_discarded()) {
                ++counts_.failed;
            } else {
                convert(conversation);
            }
        });
        zip_read(zip_, entry.name, [&](const char *data, std::size_t size) { return splitter.feed(data, size); });
    }

    // The rest of the library, linked to the conversation it came from.
    for (const auto &[key, entry] : files_) {
        if (limit_ > 0) {
            break;
        }
        if (stored_.count(key)) {
            continue;
        }
        if (!wanted(key)) {
            ++counts_.skipped_files;
            counts_.skipped_bytes += static_cast<std::int64_t>(entry->size);
            continue;
        }
        std::array<std::string, 3> where;
        auto listed = library_.find(key);
        if (listed != library_.end()) {
            auto node = placed_.find(listed->second.message);
            if (node != placed_.end()) {
                where = node->second;
            } else if (std::optional<Conversation> owner = context_.store.conversation(listed->second.thread)) {
                where = {owner->id, "", owner->project};
            }
        }
        store_file(key, where[0], where[2], where[1], 0);
        report("running");
    }
    report("completed");
    std::cerr << "harmony-api: ChatGPT import done: " << counts_.conversations << " conversations, "
              << counts_.messages << " messages, " << counts_.files << " files, " << counts_.skipped_files
              << " files skipped\n";
}

std::atomic<bool> importing{false};

}  // namespace

std::optional<HttpResponse> handle_import_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts) {
    if (parts.size() != 4 || parts[1] != "harmony" || parts[2] != "import" || parts[3] != "chatgpt") {
        return std::nullopt;
    }
    if (!context.owner) {
        return error_response(403, "forbidden", "Only the owner can import from this machine.");
    }
    if (request.method == "GET") {
        std::optional<Kten> record = context.store.setting("import.chatgpt");
        return ok_response(record ? import_json(*record) : json{{"status", "none"}});
    }
    if (request.method != "POST") {
        return std::nullopt;
    }
    json body = body_json(request);
    std::string zip = json_text(body, "path");
    int limit = body.value("limit", 0);
    if (zip.empty() || ::access(zip.c_str(), R_OK) != 0) {
        return error_response(400, "invalid_request", "Give the path of a readable ChatGPT export zip.");
    }
    if (importing.exchange(true)) {
        return error_response(409, "busy", "An import is already running.");
    }
    context.store.set_setting("import.chatgpt", import_record("running", {}, "", zip));
    ApiContext *owner = &context;
    std::thread([owner, zip, limit] {
        ChatGptImport(*owner, zip, limit).run();
        importing = false;
    }).detach();
    return ok_response({{"status", "running"}});
}

}  // namespace harmony
