// Account exports: everything a person keeps here, zipped, downloadable for a
// day through a link that is its own capability.

#include <spawn.h>
#include <sys/wait.h>

#include <filesystem>
#include <fstream>
#include <iostream>
#include <thread>

#include "api_internal.h"
#include "harmony/encoding.h"

extern char **environ;

namespace harmony {

namespace fs = std::filesystem;

namespace {

constexpr std::int64_t export_lifetime_ms = 24LL * 60 * 60 * 1000;

Kten export_record(const std::string &token, const std::string &status, std::int64_t created,
                  std::int64_t expires = 0, std::int64_t size = 0) {
    return Kten::object("Export")
        .set("token", token)
        .set("status", status)
        .set("created", created)
        .set("expires", expires)
        .set("size", size);
}

bool write_json(const fs::path &path, const json &value) {
    std::error_code error;
    fs::create_directories(path.parent_path(), error);
    std::ofstream out(path, std::ios::binary);
    out << value.dump(2) << '\n';
    return static_cast<bool>(out);
}

std::string safe_name(std::string name) {
    for (char &c : name) {
        if (c == '/' || c == '\\' || c == ':' || static_cast<unsigned char>(c) < 32) {
            c = '_';
        }
    }
    return name.empty() || name[0] == '.' ? "file" + name : name;
}

// Zips `folder`'s contents into `zip` with the system's zip, which handles
// files and archives larger than 4 GB.
bool zip_folder(const fs::path &folder, const fs::path &zip) {
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
#ifdef __APPLE__
    posix_spawn_file_actions_addchdir(&actions, folder.c_str());
#else
    posix_spawn_file_actions_addchdir_np(&actions, folder.c_str());
#endif
    std::string target = zip.string();
    const char *argv[] = {"zip", "-r", "-q", "-X", target.c_str(), ".", nullptr};
    pid_t pid = 0;
    int spawned = posix_spawnp(&pid, "zip", &actions, nullptr, const_cast<char *const *>(argv), environ);
    posix_spawn_file_actions_destroy(&actions);
    int status = 0;
    return spawned == 0 && ::waitpid(pid, &status, 0) == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

json memory_json(const Store &store) {
    json entries = json::array();
    for (const MemoryEntry &entry : store.memories()) {
        entries.push_back({{"id", entry.id},
                           {"text", entry.text},
                           {"reason", entry.reason},
                           {"source", entry.source},
                           {"durability", entry.durability},
                           {"created", entry.created}});
    }
    json pages = json::array();
    for (const MemoryPage &page : store.memory_pages()) {
        pages.push_back({{"id", page.id},
                         {"title", page.title},
                         {"summary", page.summary},
                         {"content", page.content},
                         {"created", page.created},
                         {"updated", page.updated}});
    }
    std::optional<Kten> document = store.setting("memory.document");
    return {{"document", document ? document->text_or("document") : ""}, {"memories", entries}, {"pages", pages}};
}

// Writes the person's data under `folder` as JSON, with their files as is.
void write_account(ApiContext &context, const fs::path &folder, const std::string &base) {
    const Store &store = context.store;
    json account = account_json(context.accounts, context);
    std::optional<Kten> preferences = store.setting("preferences");
    account["instructions"] = preferences ? preferences->text_or("content") : "";
    write_json(folder / "account.json", account);
    write_json(folder / "memory.json", memory_json(store));

    json projects = json::array();
    for (const Project &project : store.projects()) {
        projects.push_back({{"id", project.id},
                            {"name", project.name},
                            {"instructions", project.instructions},
                            {"created", project.created},
                            {"updated", project.updated},
                            {"archived", project.archived}});
        for (const Conversation &conversation : store.conversations(project.id)) {
            write_json(folder / "conversations" / (conversation.id + ".json"),
                       {{"conversation", conversation_json(conversation, false)},
                        {"project", project.id},
                        {"messages", display_messages(store.active_path(conversation.id), conversation.id, base)}});
        }
    }
    write_json(folder / "projects.json", projects);

    std::error_code error;
    fs::create_directories(folder / "files", error);
    for (const auto &[key, record] : store.settings_with_prefix("file.")) {
        std::string id = key.substr(5);
        fs::path source = fs::path(store.files_directory()) / id;
        if (fs::exists(source, error)) {
            fs::copy_file(source, folder / "files" / (id + "-" + safe_name(record.text_or("filename"))),
                          fs::copy_options::overwrite_existing, error);
        }
    }
    std::ofstream(folder / "README.txt")
        << "Your HarmonyAI data.\n\n"
           "account.json        your plan, usage, subscription and custom instructions\n"
           "projects.json       your projects\n"
           "conversations/      each conversation with its messages, one JSON file each\n"
           "memory.json         the memory document, individual memories and pages\n"
           "files/              the files and images you added or created\n";
}

}  // namespace

Exports::Exports(Store &registry, std::string directory)
    : registry_(registry), directory_(std::move(directory)) {
    std::error_code error;
    fs::create_directories(directory_, error);
    // A restart ends the work in progress; those exports have to be asked again.
    for (const auto &[key, record] : registry_.settings_with_prefix("export.")) {
        if (record.text_or("status") == "preparing") {
            fs::remove_all(fs::path(directory_) / (record.text_or("token") + ".tmp"), error);
            registry_.set_setting(key, export_record(record.text_or("token"), "failed", record.int_or("created")));
        }
    }
}

json Exports::describe(const std::string &user, const std::string &base) const {
    std::optional<Kten> record = registry_.setting("export." + user);
    if (!record || (record->text_or("status") == "ready" && record->int_or("expires") <= store_now())) {
        return {{"status", "none"}};
    }
    json out = {{"status", record->text_or("status")}, {"createdAt", record->int_or("created")}};
    if (record->text_or("status") == "ready") {
        out["url"] = base + "/api/exports/" + record->text_or("token");
        out["expiresAt"] = record->int_or("expires");
        out["sizeBytes"] = record->int_or("size");
    }
    return out;
}

json Exports::start(ApiContext &context, const std::string &base) {
    std::string user = context.user;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::optional<Kten> record = registry_.setting("export." + user);
        if (record && record->text_or("status") == "preparing") {
            return describe(user, base);
        }
        remove_files(user);
        std::string token = random_hex(24);
        registry_.set_setting("export." + user, export_record(token, "preparing", store_now()));
        std::thread([this, &context, user, token, base] { build(context, user, token, base); }).detach();
    }
    return describe(user, base);
}

void Exports::build(ApiContext &context, const std::string &user, const std::string &token,
                    const std::string &base) {
    fs::path folder = fs::path(directory_) / (token + ".tmp");
    fs::path zip = fs::path(directory_) / (token + ".zip");
    std::error_code error;
    fs::remove_all(folder, error);
    fs::create_directories(folder, error);
    write_account(context, folder, base);
    bool zipped = zip_folder(folder, zip);
    fs::remove_all(folder, error);
    std::uintmax_t size = zipped ? fs::file_size(zip, error) : 0;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::optional<Kten> record = registry_.setting("export." + user);
        if (!record || record->text_or("token") != token) {
            fs::remove(zip, error);
            return;
        }
        if (!zipped) {
            std::cerr << "harmony-api: the export for " << user << " could not be zipped\n";
        }
        registry_.set_setting("export." + user,
                              export_record(token, zipped ? "ready" : "failed", record->int_or("created"),
                                            zipped ? store_now() + export_lifetime_ms : 0,
                                            static_cast<std::int64_t>(size)));
    }
    context.hub.publish(user_topic(), "export_updated", describe(user, base));
}

std::optional<HttpResponse> Exports::download(const std::string &token) {
    if (token.empty() || token.find_first_not_of("0123456789abcdef") != std::string::npos) {
        return std::nullopt;
    }
    for (const auto &[key, record] : registry_.settings_with_prefix("export.")) {
        if (record.text_or("token") == token && record.text_or("status") == "ready" &&
            record.int_or("expires") > store_now()) {
            HttpResponse response;
            response.content_type = "application/zip";
            response.file_path = (fs::path(directory_) / (token + ".zip")).string();
            response.download = "harmony-export.zip";
            return response;
        }
    }
    return std::nullopt;
}

void Exports::remove_files(const std::string &user) {
    std::optional<Kten> record = registry_.setting("export." + user);
    if (!record) {
        return;
    }
    std::error_code error;
    fs::remove(fs::path(directory_) / (record->text_or("token") + ".zip"), error);
}

void Exports::forget(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    remove_files(user);
    registry_.remove_setting("export." + user);
}

void Exports::prune() {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto &[key, record] : registry_.settings_with_prefix("export.")) {
        if (record.text_or("status") == "ready" && record.int_or("expires") <= store_now()) {
            remove_files(key.substr(7));
            registry_.remove_setting(key);
        }
    }
}

}  // namespace harmony
