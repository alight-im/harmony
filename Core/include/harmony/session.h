#ifndef HARMONY_SESSION_H
#define HARMONY_SESSION_H

// What the harness remembers between turns.
//
// A conversation is not one question: the model is handed the whole exchange
// each turn, so a follow-up means what it says. Each HTTP/WebSocket turn owns
// its session and loads the selected branch from the store.

#include <cstddef>
#include <string>
#include <utility>
#include <vector>

#include "harmony/message.h"

namespace harmony {

struct Session {
    std::vector<Message> history;
    // The stored conversation this session is written to, and the message it
    // currently ends on. Empty when the harness runs without a store.
    std::string stored;
    std::string leaf;
    // The route that produced the cached history. A changed route rebuilds and
    // filters history before it is sent to another model.
    std::string provider;
    std::string model;
    // What the last model call's prompt came to in the provider's own tokens,
    // which compaction trusts over its character estimate; 0 until a call
    // answers and again after a fold.
    long long prompt_tokens = 0;
};

}  // namespace harmony

#endif
