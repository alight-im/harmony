#ifndef HARMONY_GATEWAY_HTTP_H
#define HARMONY_GATEWAY_HTTP_H

// The HTTP the backends share: a JSON POST whose answer is a server-sent event
// stream, and a plain GET. Internal to the gateway.

#include <functional>
#include <string>
#include <vector>

#include "harmony/gateway.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {

// A token count at `path` inside `object`, or 0 when absent or not a number.
inline long long token_count(const nlohmann::json &object, std::initializer_list<const char *> path) {
    const nlohmann::json *at = &object;
    for (const char *key : path) {
        if (!at->is_object() || !at->contains(key)) {
            return 0;
        }
        at = &(*at)[key];
    }
    return at->is_number() ? at->get<long long>() : 0;
}

struct HttpResult {
    bool reached = false;
    long status = 0;
    // The body, when it was not an event stream (an error, or a GET).
    std::string body;
    std::string transport_error;
    bool cancelled = false;
};

using SseHandler = std::function<void(const std::string &event, const std::string &data)>;

// POSTs `payload`; each event of a 2xx event-stream answer goes to `on_event`.
HttpResult http_post_stream(const std::string &url, const std::vector<std::string> &headers,
                            const std::string &payload, const SseHandler &on_event,
                            const std::function<bool()> &cancelled);

HttpResult http_get(const std::string &url, const std::vector<std::string> &headers,
                    long timeout_seconds);
HttpResult http_post(const std::string &url, const std::vector<std::string> &headers,
                     const std::string &body, long timeout_seconds);

// The error a failed exchange answers with.
AIError http_error(const HttpResult &result);

}  // namespace harmony

#endif
