#include "harmony/store.h"

#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <random>

#include "harmony/paths.h"
#include "store_codec.h"

namespace harmony {
namespace {

template <typename T>
void upsert(std::vector<T> &items, T item) {
    for (T &existing : items) {
        if (existing.id == item.id) {
            existing = std::move(item);
            return;
        }
    }
    items.push_back(std::move(item));
}

template <typename T>
void erase_id(std::vector<T> &items, const std::string &id) {
    items.erase(std::remove_if(items.begin(), items.end(), [&](const T &item) { return item.id == id; }),
                items.end());
}

template <typename T>
const T *find_id(const std::vector<T> &items, const std::string &id) {
    for (const T &item : items) {
        if (item.id == id) {
            return &item;
        }
    }
    return nullptr;
}

bool make_directories(const std::string &path) {
    std::size_t at = 0;
    while (at != std::string::npos) {
        at = path.find('/', at + 1);
        std::string prefix = path.substr(0, at);
        if (!prefix.empty() && ::mkdir(prefix.c_str(), 0700) != 0 && errno != EEXIST) {
            return false;
        }
    }
    return true;
}

bool open_log(const std::string &path, KtenLog &log, KtenLogContents &contents,
              std::string &error) {
    std::optional<KtenLog> opened = KtenLog::open(path, contents);
    if (!opened) {
        error = "cannot open " + path;
        return false;
    }
    if (contents.skipped > 0 || contents.truncated_tail) {
        std::fprintf(stderr, "harmony-store: %s: skipped %d damaged record(s)%s\n", path.c_str(),
                     contents.skipped, contents.truncated_tail ? ", cut off a torn tail" : "");
    }
    log = std::move(*opened);
    return true;
}

}  // namespace

std::string store_new_id() {
    static std::mutex mutex;
    static std::mt19937_64 engine{std::random_device{}()};
    std::lock_guard<std::mutex> lock(mutex);
    std::uint64_t high = engine();
    std::uint64_t low = engine();
    high = (high & 0xFFFFFFFFFFFF0FFFull) | 0x0000000000004000ull;
    low = (low & 0x3FFFFFFFFFFFFFFFull) | 0x8000000000000000ull;
    char text[37];
    std::snprintf(text, sizeof(text), "%08llx-%04llx-%04llx-%04llx-%012llx",
                  static_cast<unsigned long long>(high >> 32),
                  static_cast<unsigned long long>((high >> 16) & 0xFFFF),
                  static_cast<unsigned long long>(high & 0xFFFF),
                  static_cast<unsigned long long>(low >> 48),
                  static_cast<unsigned long long>(low & 0xFFFFFFFFFFFFull));
    return text;
}

bool store_valid_id(const std::string &id) {
    if (id.empty() || id.size() > 64) {
        return false;
    }
    return std::all_of(id.begin(), id.end(), [](char c) {
        return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || c == '-';
    });
}

std::int64_t store_now() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
               std::chrono::system_clock::now().time_since_epoch())
        .count();
}

std::string local_project(Store &store) {
    for (const Project &project : store.projects()) {
        if (project.name == "Local") {
            return project.id;
        }
    }
    std::optional<Project> created = store.create_project("Local", "");
    return created ? created->id : "";
}

std::string work_project(Store &store) {
    std::optional<Kten> saved = store.setting("work.project");
    std::string id = saved ? saved->text_or("id") : "";
    if (!id.empty() && store.project(id)) {
        return id;
    }
    std::optional<Project> created = store.create_project("Work", "");
    if (!created || !store.set_setting("work.project", Kten::object("WorkProject").set("id", created->id))) {
        return "";
    }
    return created->id;
}

bool is_work_project(const Store &store, const std::string &id) {
    std::optional<Kten> saved = store.setting("work.project");
    return saved && !id.empty() && saved->text_or("id") == id;
}

std::string remembered(const Store &store) {
    std::optional<Kten> document = store.setting("memory.document");
    std::string memory = document ? document->text_or("document") : "";
    if (memory.empty()) {
        for (const MemoryEntry &entry : store.memories()) {
            memory += "- " + entry.text + "\n";
        }
    }
    return memory;
}

std::string Store::default_directory() {
    if (const char *override_dir = std::getenv("HARMONY_STORE_DIR")) {
        if (override_dir[0] != '\0') {
            return override_dir;
        }
    }
    return harmony_directory() + "/store";
}

std::unique_ptr<Store> Store::open(const std::string &directory, std::string &error) {
    if (!make_directories(directory + "/conversations") || !make_directories(directory + "/trash") ||
        !make_directories(directory + "/files")) {
        error = "cannot create " + directory;
        return nullptr;
    }
    std::unique_ptr<Store> store(new Store());
    store->directory_ = directory;

    std::string lock_path = directory + "/lock";
    store->lock_fd_ = ::open(lock_path.c_str(), O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (store->lock_fd_ < 0 || ::flock(store->lock_fd_, LOCK_EX | LOCK_NB) != 0) {
        error = "another harmony core has " + directory + " open";
        return nullptr;
    }

    KtenLogContents projects;
    if (!open_log(directory + "/projects.kten", store->projects_log_, projects, error)) {
        return nullptr;
    }
    for (const Kten &record : projects.records) {
        std::string id = record.text_or("id");
        if (record.tag() == "Project") {
            upsert(store->projects_, decode_project(record));
        } else if (record.tag() == "ProjectDeleted") {
            erase_id(store->projects_, id);
        } else if (record.tag() == "Page") {
            upsert(store->pages_, decode_page(record));
        } else if (record.tag() == "PageDeleted") {
            erase_id(store->pages_, id);
        }
    }

    KtenLogContents conversations;
    if (!open_log(directory + "/conversations.kten", store->conversations_log_, conversations,
                  error)) {
        return nullptr;
    }
    for (const Kten &record : conversations.records) {
        if (record.tag() == "Conversation") {
            upsert(store->conversations_, decode_conversation(record));
        } else if (record.tag() == "ConversationDeleted") {
            erase_id(store->conversations_, record.text_or("id"));
        }
    }
    for (const Conversation &conversation : store->conversations_) {
        if (conversation.pinned_at > 0) {
            store->pinned_.insert(conversation.id);
        }
    }

    KtenLogContents memory;
    if (!open_log(directory + "/memory.kten", store->memory_log_, memory, error)) {
        return nullptr;
    }
    for (const Kten &record : memory.records) {
        const Kten *status = record.get("status");
        // Memories once waited for approval; the rejected ones are gone.
        if (record.tag() == "Memory" && status && status->tag() == "Rejected") {
            erase_id(store->memories_, record.text_or("id"));
        } else if (record.tag() == "Memory") {
            upsert(store->memories_, decode_memory(record));
        } else if (record.tag() == "MemoryDeleted") {
            erase_id(store->memories_, record.text_or("id"));
        } else if (record.tag() == "MemoryPage") {
            upsert(store->memory_pages_, decode_memory_page(record));
        } else if (record.tag() == "MemoryPageDeleted") {
            erase_id(store->memory_pages_, record.text_or("id"));
        }
    }

    KtenLogContents settings;
    if (!open_log(directory + "/settings.kten", store->settings_log_, settings, error)) {
        return nullptr;
    }
    for (const Kten &record : settings.records) {
        if (const Kten *value = record.get("value")) {
            store->settings_[record.text_or("key")] = *value;
        } else {
            store->settings_.erase(record.text_or("key"));
        }
    }
    return store;
}

Store::~Store() {
    if (lock_fd_ >= 0) {
        ::close(lock_fd_);
    }
}

// --- Projects ------------------------------------------------------------------

std::vector<Project> Store::projects() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return projects_;
}

std::optional<Project> Store::project(const std::string &id) const {
    std::lock_guard<std::mutex> lock(mutex_);
    const Project *found = find_id(projects_, id);
    return found ? std::optional<Project>(*found) : std::nullopt;
}

std::optional<Project> Store::create_project(const std::string &name,
                                             const std::string &instructions) {
    Project project;
    project.id = store_new_id();
    project.name = name;
    project.instructions = instructions;
    project.created = project.updated = store_now();
    std::lock_guard<std::mutex> lock(mutex_);
    if (!projects_log_.append(encode_project(project))) {
        return std::nullopt;
    }
    projects_.push_back(project);
    return project;
}

bool Store::update_project(Project project) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(projects_, project.id)) {
        return false;
    }
    project.updated = store_now();
    if (!projects_log_.append(encode_project(project))) {
        return false;
    }
    upsert(projects_, std::move(project));
    return true;
}

bool Store::delete_project(const std::string &id) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(projects_, id)) {
        return false;
    }
    std::vector<std::string> doomed;
    for (const Conversation &conversation : conversations_) {
        if (conversation.project == id) {
            doomed.push_back(conversation.id);
        }
    }
    for (const std::string &conversation : doomed) {
        if (!remove_conversation(conversation)) {
            return false;
        }
    }
    for (const WorkspacePage &page : std::vector<WorkspacePage>(pages_)) {
        if (page.project == id) {
            if (!projects_log_.append(encode_deleted("Page", page.id))) {
                return false;
            }
            erase_id(pages_, page.id);
        }
    }
    if (!projects_log_.append(encode_deleted("Project", id))) {
        return false;
    }
    erase_id(projects_, id);
    return true;
}

// --- Pages -----------------------------------------------------------------------

std::vector<WorkspacePage> Store::pages(const std::string &project) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<WorkspacePage> out;
    for (const WorkspacePage &page : pages_) {
        if (page.project == project) {
            out.push_back(page);
        }
    }
    return out;
}

std::optional<WorkspacePage> Store::create_page(WorkspacePage page) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(projects_, page.project)) {
        return std::nullopt;
    }
    page.id = store_new_id();
    page.created = page.updated = store_now();
    if (!projects_log_.append(encode_page(page))) {
        return std::nullopt;
    }
    pages_.push_back(page);
    return page;
}

bool Store::update_page(WorkspacePage page) {
    std::lock_guard<std::mutex> lock(mutex_);
    const WorkspacePage *existing = find_id(pages_, page.id);
    if (!existing) {
        return false;
    }
    page.project = existing->project;
    page.created = existing->created;
    page.updated = store_now();
    if (!projects_log_.append(encode_page(page))) {
        return false;
    }
    upsert(pages_, std::move(page));
    return true;
}

bool Store::delete_page(const std::string &id) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(pages_, id) || !projects_log_.append(encode_deleted("Page", id))) {
        return false;
    }
    erase_id(pages_, id);
    return true;
}

// --- Memory ----------------------------------------------------------------------

std::vector<MemoryEntry> Store::memories() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return memories_;
}

std::optional<MemoryEntry> Store::add_memory(MemoryEntry entry) {
    entry.id = store_new_id();
    entry.created = store_now();
    std::lock_guard<std::mutex> lock(mutex_);
    if (!memory_log_.append(encode_memory(entry))) {
        return std::nullopt;
    }
    memories_.push_back(entry);
    return entry;
}

std::optional<Kten> Store::setting(const std::string &key) const {
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = settings_.find(key);
    return found == settings_.end() ? std::nullopt : std::optional<Kten>(found->second);
}

bool Store::set_setting(const std::string &key, const Kten &value) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!settings_log_.append(Kten::object("Setting").set("key", key).set("value", value))) {
        return false;
    }
    settings_[key] = value;
    return true;
}

bool Store::remove_setting(const std::string &key) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!settings_.count(key)) {
        return true;
    }
    if (!settings_log_.append(Kten::object("Setting").set("key", key))) {
        return false;
    }
    settings_.erase(key);
    return true;
}

std::vector<std::pair<std::string, Kten>> Store::settings_with_prefix(
    const std::string &prefix) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<std::pair<std::string, Kten>> out;
    for (auto it = settings_.lower_bound(prefix); it != settings_.end(); ++it) {
        if (it->first.compare(0, prefix.size(), prefix) != 0) {
            break;
        }
        out.emplace_back(it->first, it->second);
    }
    return out;
}

bool Store::delete_memory(const std::string &id) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(memories_, id) || !memory_log_.append(encode_deleted("Memory", id))) {
        return false;
    }
    erase_id(memories_, id);
    return true;
}

std::vector<MemoryPage> Store::memory_pages() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return memory_pages_;
}

std::optional<MemoryPage> Store::memory_page(const std::string &id) const {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const MemoryPage &page : memory_pages_) {
        if (page.id == id) {
            return page;
        }
    }
    return std::nullopt;
}

std::optional<MemoryPage> Store::save_memory_page(MemoryPage page) {
    std::lock_guard<std::mutex> lock(mutex_);
    page.updated = store_now();
    page.created = page.updated;
    for (const MemoryPage &existing : memory_pages_) {
        if (existing.id == page.id) {
            page.created = existing.created;
        }
    }
    if (page.id.empty() || !memory_log_.append(encode_memory_page(page))) {
        return std::nullopt;
    }
    upsert(memory_pages_, page);
    return page;
}

bool Store::delete_memory_page(const std::string &id) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_id(memory_pages_, id) || !memory_log_.append(encode_deleted("MemoryPage", id))) {
        return false;
    }
    erase_id(memory_pages_, id);
    return true;
}

}  // namespace harmony
