#ifndef HARMONY_STORE_CODEC_H
#define HARMONY_STORE_CODEC_H

// How each stored value is spelled as a Kten record. A record is a tagged
// object named after what it holds; a removal is `<Name>Deleted { id }`.

#include <string>

#include "harmony/kten.h"
#include "harmony/store.h"

namespace harmony {

Kten encode_project(const Project &project);
Project decode_project(const Kten &record);

Kten encode_page(const WorkspacePage &page);
WorkspacePage decode_page(const Kten &record);

Kten encode_conversation(const Conversation &conversation);
Conversation decode_conversation(const Kten &record);

Kten encode_stored_message(const StoredMessage &message);
StoredMessage decode_stored_message(const Kten &record);

Kten encode_memory(const MemoryEntry &entry);
MemoryEntry decode_memory(const Kten &record);
Kten encode_memory_page(const MemoryPage &page);
MemoryPage decode_memory_page(const Kten &record);

Kten encode_deleted(const std::string &tag, const std::string &id);

}  // namespace harmony

#endif
