#include <cstdio>
#include <algorithm>

#include "harmony/store.h"
#include "store_codec.h"

namespace harmony {
namespace {

const StoredMessage *find_message(const std::vector<StoredMessage> &messages,
                                  const std::string &id) {
    for (const StoredMessage &message : messages) {
        if (message.id == id) {
            return &message;
        }
    }
    return nullptr;
}

Conversation *find_conversation(std::vector<Conversation> &conversations, const std::string &id) {
    for (Conversation &conversation : conversations) {
        if (conversation.id == id) {
            return &conversation;
        }
    }
    return nullptr;
}

}  // namespace

std::string Store::thread_path(const std::string &conversation) const {
    return directory_ + "/conversations/" + conversation + ".kten";
}

Store::Thread *Store::thread(const std::string &conversation) const {
    auto found = threads_.find(conversation);
    if (found != threads_.end()) {
        return &found->second;
    }
    if (!store_valid_id(conversation)) {
        return nullptr;
    }
    bool known = false;
    for (const Conversation &existing : conversations_) {
        known = known || existing.id == conversation;
    }
    if (!known) {
        return nullptr;
    }
    KtenLogContents contents;
    std::optional<KtenLog> log = KtenLog::open(thread_path(conversation), contents);
    if (!log) {
        return nullptr;
    }
    if (contents.skipped > 0 || contents.truncated_tail) {
        std::fprintf(stderr, "harmony-store: conversation %s: skipped %d damaged record(s)%s\n",
                     conversation.c_str(), contents.skipped,
                     contents.truncated_tail ? ", cut off a torn tail" : "");
    }
    Thread thread;
    thread.log = std::move(*log);
    for (const Kten &record : contents.records) {
        if (record.tag() != "Message") {
            continue;
        }
        StoredMessage message = decode_stored_message(record);
        bool replaced = false;
        for (StoredMessage &existing : thread.messages) {
            if (existing.id == message.id) {
                existing = message;
                replaced = true;
            }
        }
        if (!replaced) {
            thread.messages.push_back(std::move(message));
        }
    }
    return &threads_.emplace(conversation, std::move(thread)).first->second;
}

bool Store::write_conversation(Conversation &conversation) {
    if (!conversations_log_.append(encode_conversation(conversation))) {
        return false;
    }
    if (Conversation *existing = find_conversation(conversations_, conversation.id)) {
        *existing = conversation;
    } else {
        conversations_.push_back(conversation);
    }
    if (conversation.pinned_at > 0) {
        pinned_.insert(conversation.id);
    } else {
        pinned_.erase(conversation.id);
    }
    return true;
}

bool Store::remove_conversation(const std::string &id) {
    if (!conversations_log_.append(encode_deleted("Conversation", id))) {
        return false;
    }
    for (auto it = conversations_.begin(); it != conversations_.end(); ++it) {
        if (it->id == id) {
            conversations_.erase(it);
            break;
        }
    }
    threads_.erase(id);
    pinned_.erase(id);
    if (store_valid_id(id)) {
        std::string trash = directory_ + "/trash/" + id + ".kten";
        std::rename(thread_path(id).c_str(), trash.c_str());
    }
    return true;
}

// --- Conversations -----------------------------------------------------------------

std::vector<Conversation> Store::conversations(const std::string &project) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<Conversation> out;
    for (const Conversation &conversation : conversations_) {
        if (conversation.project == project) {
            out.push_back(conversation);
        }
    }
    std::stable_sort(out.begin(), out.end(), [](const Conversation &a, const Conversation &b) {
        return a.updated > b.updated;
    });
    return out;
}

std::vector<Conversation> Store::all_conversations() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return conversations_;
}

std::vector<Conversation> Store::pinned_conversations(const std::string &project) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<Conversation> out;
    for (const std::string &id : pinned_) {
        for (const Conversation &conversation : conversations_) {
            if (conversation.id == id && conversation.project == project) {
                out.push_back(conversation);
            }
        }
    }
    std::sort(out.begin(), out.end(),
              [](const Conversation &a, const Conversation &b) { return a.pinned_at > b.pinned_at; });
    return out;
}

std::optional<Conversation> Store::conversation(const std::string &id) const {
    std::lock_guard<std::mutex> lock(mutex_);
    for (const Conversation &conversation : conversations_) {
        if (conversation.id == id) {
            return conversation;
        }
    }
    return std::nullopt;
}

std::optional<Conversation> Store::create_conversation(const std::string &project,
                                                       const std::string &title,
                                                       const std::string &model) {
    std::lock_guard<std::mutex> lock(mutex_);
    bool known = false;
    for (const Project &existing : projects_) {
        known = known || existing.id == project;
    }
    if (!known) {
        return std::nullopt;
    }
    Conversation conversation;
    conversation.id = store_new_id();
    conversation.project = project;
    conversation.title = title;
    conversation.model = model;
    conversation.created = conversation.updated = store_now();
    if (!write_conversation(conversation)) {
        return std::nullopt;
    }
    return conversation;
}

bool Store::update_conversation(Conversation conversation) {
    std::lock_guard<std::mutex> lock(mutex_);
    Conversation *existing = find_conversation(conversations_, conversation.id);
    if (!existing) {
        return false;
    }
    bool known_project = false;
    for (const Project &project : projects_) {
        known_project = known_project || project.id == conversation.project;
    }
    if (!known_project) {
        conversation.project = existing->project;
    }
    conversation.leaf = existing->leaf;
    // Writers hold copies read a while ago; the newest read and reply win.
    conversation.read_at = std::max(conversation.read_at, existing->read_at);
    conversation.last_reply_at = std::max(conversation.last_reply_at, existing->last_reply_at);
    conversation.created = existing->created;
    conversation.updated = existing->updated;
    return write_conversation(conversation);
}

bool Store::delete_conversation(const std::string &id) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!find_conversation(conversations_, id)) {
        return false;
    }
    return remove_conversation(id);
}

// --- Messages ------------------------------------------------------------------------

std::vector<StoredMessage> Store::messages(const std::string &conversation) const {
    std::lock_guard<std::mutex> lock(mutex_);
    Thread *found = thread(conversation);
    return found ? found->messages : std::vector<StoredMessage>{};
}

std::vector<StoredMessage> Store::active_path(const std::string &conversation) const {
    std::string leaf;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        for (const Conversation &existing : conversations_) {
            if (existing.id == conversation) {
                leaf = existing.leaf;
            }
        }
    }
    return path_to(conversation, leaf);
}

std::vector<StoredMessage> Store::path_to(const std::string &conversation,
                                          const std::string &message) const {
    std::lock_guard<std::mutex> lock(mutex_);
    Thread *found = thread(conversation);
    std::vector<StoredMessage> path;
    if (!found) {
        return path;
    }
    const StoredMessage *at = find_message(found->messages, message);
    while (at && path.size() <= found->messages.size()) {
        path.push_back(*at);
        at = at->parent.empty() ? nullptr : find_message(found->messages, at->parent);
    }
    return std::vector<StoredMessage>(path.rbegin(), path.rend());
}

std::vector<StoredMessage> Store::siblings(const std::string &conversation,
                                           const std::string &message) const {
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<StoredMessage> out;
    Thread *found = thread(conversation);
    const StoredMessage *target = found ? find_message(found->messages, message) : nullptr;
    if (!target) {
        return out;
    }
    for (const StoredMessage &candidate : found->messages) {
        if (candidate.parent == target->parent) {
            out.push_back(candidate);
        }
    }
    return out;
}

std::optional<StoredMessage> Store::append_message(const std::string &conversation,
                                                   const std::string &parent, Message message,
                                                   const std::string &model,
                                                   MessageStatus status) {
    std::lock_guard<std::mutex> lock(mutex_);
    Thread *found = thread(conversation);
    Conversation *owner = find_conversation(conversations_, conversation);
    if (!found || !owner || (!parent.empty() && !find_message(found->messages, parent))) {
        return std::nullopt;
    }
    StoredMessage stored;
    stored.id = store_new_id();
    stored.parent = parent;
    stored.model = model;
    stored.created = store_now();
    stored.status = status;
    stored.message = std::move(message);
    if (!found->log.append(encode_stored_message(stored))) {
        return std::nullopt;
    }
    found->messages.push_back(stored);
    Conversation updated = *owner;
    updated.leaf = stored.id;
    updated.updated = stored.created;
    if (!write_conversation(updated)) {
        return std::nullopt;
    }
    return stored;
}

bool Store::update_message(const std::string &conversation, StoredMessage message) {
    std::lock_guard<std::mutex> lock(mutex_);
    Thread *found = thread(conversation);
    if (!found) {
        return false;
    }
    for (StoredMessage &existing : found->messages) {
        if (existing.id != message.id) {
            continue;
        }
        message.parent = existing.parent;
        message.created = existing.created;
        if (!found->log.append(encode_stored_message(message))) {
            return false;
        }
        existing = std::move(message);
        return true;
    }
    return false;
}

bool Store::import_conversation(const Conversation &conversation,
                                const std::vector<StoredMessage> &messages) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!store_valid_id(conversation.id) || find_conversation(conversations_, conversation.id)) {
        return false;
    }
    bool known_project = false;
    for (const Project &project : projects_) {
        known_project = known_project || project.id == conversation.project;
    }
    if (!known_project) {
        return false;
    }
    // One write for the whole thread, then a rename, so a crash leaves either
    // no thread or all of it.
    std::string text;
    for (const StoredMessage &message : messages) {
        text += kten_log_line(encode_stored_message(message));
    }
    std::string path = thread_path(conversation.id);
    std::string partial = path + ".partial";
    std::FILE *file = std::fopen(partial.c_str(), "wb");
    if (!file) {
        return false;
    }
    bool written = std::fwrite(text.data(), 1, text.size(), file) == text.size();
    written = std::fflush(file) == 0 && written;
    written = std::fclose(file) == 0 && written;
    if (!written || std::rename(partial.c_str(), path.c_str()) != 0) {
        std::remove(partial.c_str());
        return false;
    }
    Conversation record = conversation;
    if (!write_conversation(record)) {
        std::remove(path.c_str());
        return false;
    }
    return true;
}

bool Store::restamp_conversation(const std::string &id, std::int64_t created, std::int64_t updated) {
    std::lock_guard<std::mutex> lock(mutex_);
    Conversation *existing = find_conversation(conversations_, id);
    if (!existing) {
        return false;
    }
    Conversation changed = *existing;
    changed.created = created;
    changed.updated = updated;
    changed.read_at = std::max(changed.read_at, updated);
    changed.last_reply_at = updated;
    return write_conversation(changed);
}

bool Store::select_branch(const std::string &conversation, const std::string &message) {
    std::lock_guard<std::mutex> lock(mutex_);
    Thread *found = thread(conversation);
    Conversation *owner = find_conversation(conversations_, conversation);
    if (!found || !owner || !find_message(found->messages, message)) {
        return false;
    }
    std::string leaf = message;
    for (std::size_t steps = 0; steps <= found->messages.size(); ++steps) {
        std::string newest_child;
        for (const StoredMessage &candidate : found->messages) {
            if (candidate.parent == leaf) {
                newest_child = candidate.id;
            }
        }
        if (newest_child.empty()) {
            break;
        }
        leaf = newest_child;
    }
    Conversation updated = *owner;
    updated.leaf = leaf;
    return write_conversation(updated);
}

}  // namespace harmony
