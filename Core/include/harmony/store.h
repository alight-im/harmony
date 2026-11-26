#ifndef HARMONY_STORE_H
#define HARMONY_STORE_H

// Everything the core keeps: projects, their workspace pages, conversations and
// every message in them, and memory.
//
// It lives in one directory of `.kten` logs (see kten_log.h):
//
//   projects.kten            Project / Page records and their tombstones
//   conversations.kten       Conversation records and their tombstones
//   conversations/<id>.kten  every Message of one conversation, as a tree
//   memory.kten              Memory records and their tombstones
//   settings.kten            Setting records: a key and a value
//
// Every change appends a whole record; on load the last record for an id wins.
// Nothing is rewritten in place, so a crash loses at most the record being
// written. A conversation is a tree like Claude Code's transcripts: each message
// names its parent, an edit or a regenerate is a sibling, and the conversation
// remembers which leaf is active.
//
// One core owns a store at a time; opening takes an exclusive lock on the
// directory. Every method is safe to call from any thread.

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "harmony/kten_log.h"
#include "harmony/message.h"

namespace harmony {

struct Project {
    std::string id;
    std::string name;
    std::string instructions;
    std::int64_t created = 0;
    std::int64_t updated = 0;
    bool archived = false;
};

struct WorkspacePage {
    std::string id;
    std::string project;
    std::string parent;
    std::string title;
    std::string icon;
    std::string section;
    // The page's blocks, as the JSON array the client edits.
    std::string blocks = "[]";
    double order = 0;
    std::int64_t created = 0;
    std::int64_t updated = 0;
};

struct Conversation {
    std::string id;
    std::string project;
    std::string title;
    std::string provider;
    std::string model;
    // The thinking level last used, as the apps name it ("instant", "high").
    std::string reasoning;
    // The message the conversation currently ends on. Empty before the first.
    std::string leaf;
    std::int64_t created = 0;
    std::int64_t updated = 0;
    std::int64_t read_at = 0;
    std::int64_t last_reply_at = 0;
    std::int64_t pinned_at = 0;
    std::int64_t archived_at = 0;
};

enum class MessageStatus {
    Complete,
    Streaming,
    Stopped,
    Failed,
};

struct StoredMessage {
    std::string id;
    // Empty for a conversation's first message.
    std::string parent;
    std::string model;
    std::int64_t created = 0;
    MessageStatus status = MessageStatus::Complete;
    Message message;
};

struct MemoryEntry {
    std::string id;
    std::string text;
    std::string reason;
    // Where it came from: "manual", or the conversation it was mined from.
    std::string source;
    // "long_term", "short_term", or "temporary".
    std::string durability;
    std::int64_t created = 0;
};

// Detailed notes too long for the profile document, grouped by topic. The
// profile points at them as [[id]], and the model reads them on demand.
struct MemoryPage {
    // A kebab-case slug.
    std::string id;
    std::string title;
    std::string summary;
    std::string content;
    std::int64_t created = 0;
    std::int64_t updated = 0;
};

class Store {
public:
    // `HARMONY_STORE_DIR` when set, else `~/.harmony/store`.
    static std::string default_directory();

    // Opens the store, creating the directory when absent. On failure answers
    // null and says why in `error`.
    static std::unique_ptr<Store> open(const std::string &directory, std::string &error);

    ~Store();

    std::vector<Project> projects() const;
    std::optional<Project> project(const std::string &id) const;
    std::optional<Project> create_project(const std::string &name, const std::string &instructions);
    bool update_project(Project project);
    // Also removes the project's pages and conversations.
    bool delete_project(const std::string &id);

    std::vector<WorkspacePage> pages(const std::string &project) const;
    std::optional<WorkspacePage> create_page(WorkspacePage page);
    bool update_page(WorkspacePage page);
    bool delete_page(const std::string &id);

    // A project's conversations, most recently updated first.
    std::vector<Conversation> conversations(const std::string &project) const;
    std::optional<Conversation> conversation(const std::string &id) const;
    std::optional<Conversation> create_conversation(const std::string &project,
                                                    const std::string &title,
                                                    const std::string &model);
    bool update_conversation(Conversation conversation);
    bool delete_conversation(const std::string &id);

    // Every message of a conversation's tree, in the order they were written.
    std::vector<StoredMessage> messages(const std::string &conversation) const;
    // The root-to-leaf path the conversation currently shows.
    std::vector<StoredMessage> active_path(const std::string &conversation) const;
    // The root-to-`message` path, whichever branch it is on.
    std::vector<StoredMessage> path_to(const std::string &conversation,
                                       const std::string &message) const;
    // The messages sharing `message`'s parent, itself included, oldest first.
    std::vector<StoredMessage> siblings(const std::string &conversation,
                                        const std::string &message) const;
    // Every conversation, in every project.
    std::vector<Conversation> all_conversations() const;
    // A project's pinned conversations, most recently pinned first. Kept as a
    // small index, so it costs nothing however many chats there are.
    std::vector<Conversation> pinned_conversations(const std::string &project) const;
    // Adds a message under `parent` (empty for a root) and makes it the leaf.
    std::optional<StoredMessage> append_message(const std::string &conversation,
                                                const std::string &parent, Message message,
                                                const std::string &model,
                                                MessageStatus status = MessageStatus::Complete);
    // Replaces a message's content or status; its place in the tree stays.
    bool update_message(const std::string &conversation, StoredMessage message);
    // Makes the branch through `message` active, ending on its newest
    // descendant.
    bool select_branch(const std::string &conversation, const std::string &message);
    // Adds a whole conversation brought in from elsewhere, keeping its ids,
    // times, tree and leaf as given. Parents must come before their children.
    // Answers false when the id is taken or invalid, or the project unknown.
    bool import_conversation(const Conversation &conversation,
                             const std::vector<StoredMessage> &messages);
    // Corrects when an imported conversation began and last changed.
    bool restamp_conversation(const std::string &id, std::int64_t created, std::int64_t updated);

    std::vector<MemoryEntry> memories() const;
    std::optional<MemoryEntry> add_memory(MemoryEntry entry);
    bool delete_memory(const std::string &id);

    std::vector<MemoryPage> memory_pages() const;
    std::optional<MemoryPage> memory_page(const std::string &id) const;
    // Creates or replaces a page, keeping its creation time.
    std::optional<MemoryPage> save_memory_page(MemoryPage page);
    bool delete_memory_page(const std::string &id);

    // Small named values: preferences, model routes, documents, favorites. A
    // key names what the value is; the last write wins.
    std::optional<Kten> setting(const std::string &key) const;
    bool set_setting(const std::string &key, const Kten &value);
    bool remove_setting(const std::string &key);
    // Every setting whose key starts with `prefix`.
    std::vector<std::pair<std::string, Kten>> settings_with_prefix(const std::string &prefix) const;

    // Where uploaded files are kept.
    std::string files_directory() const { return directory_ + "/files"; }

private:
    struct Thread {
        KtenLog log;
        std::vector<StoredMessage> messages;
    };

    Store() = default;

    Thread *thread(const std::string &conversation) const;
    std::string thread_path(const std::string &conversation) const;
    bool write_conversation(Conversation &conversation);
    bool remove_conversation(const std::string &id);

    mutable std::mutex mutex_;
    std::string directory_;
    int lock_fd_ = -1;
    KtenLog projects_log_;
    KtenLog conversations_log_;
    KtenLog memory_log_;
    KtenLog settings_log_;
    std::map<std::string, Kten> settings_;
    std::vector<Project> projects_;
    std::vector<WorkspacePage> pages_;
    std::vector<Conversation> conversations_;
    // The ids of pinned conversations.
    std::set<std::string> pinned_;
    std::vector<MemoryEntry> memories_;
    std::vector<MemoryPage> memory_pages_;
    mutable std::map<std::string, Thread> threads_;
};

// The id of the project named "Local", creating it when absent. Empty when it
// cannot be created.
std::string local_project(Store &store);
// The workspace behind Work, the coding and engineering side of the app. Its
// id is kept in a setting so a project someone names "Work" is not mistaken
// for it.
std::string work_project(Store &store);
bool is_work_project(const Store &store, const std::string &id);
// What the assistant remembers about the person, as text for a prompt.
std::string remembered(const Store &store);

// A fresh random identifier (UUID v4 text).
std::string store_new_id();

// Whether `id` is safe to use as a file name: hex digits and dashes only.
bool store_valid_id(const std::string &id);

// Milliseconds since the Unix epoch.
std::int64_t store_now();

}  // namespace harmony

#endif
