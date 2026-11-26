#include "gateway_http.h"

#include "harmony/cancel.h"
#include "http_client.h"

#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

constexpr std::size_t error_body_limit = 1 << 20;

struct StreamState {
    const SseHandler *on_event = nullptr;
    std::string pending;
    std::string event;
    std::string data;
};

void feed_line(StreamState &state, std::string line) {
    if (!line.empty() && line.back() == '\r') {
        line.pop_back();
    }
    if (line.empty()) {
        if (!state.data.empty()) {
            (*state.on_event)(state.event, state.data);
        }
        state.event.clear();
        state.data.clear();
        return;
    }
    if (line[0] == ':') {
        return;
    }
    std::size_t colon = line.find(':');
    std::string field = line.substr(0, colon);
    std::string value = colon == std::string::npos ? "" : line.substr(colon + 1);
    if (!value.empty() && value[0] == ' ') {
        value.erase(0, 1);
    }
    if (field == "event") {
        state.event = value;
    } else if (field == "data") {
        if (!state.data.empty()) {
            state.data += '\n';
        }
        state.data += value;
    }
}

void feed(StreamState &state, const std::string &bytes) {
    state.pending += bytes;
    std::size_t start = 0;
    std::size_t newline;
    while ((newline = state.pending.find('\n', start)) != std::string::npos) {
        feed_line(state, state.pending.substr(start, newline - start));
        start = newline + 1;
    }
    state.pending.erase(0, start);
}

// Runs a call to its end on the shared client. A 2xx answer goes to
// `on_event` as it arrives when there is one; anything else is kept whole.
HttpResult perform(HttpCall call, const SseHandler *on_event, const std::function<bool()> *cancelled) {
    HttpExchange exchange(std::move(call));
    HttpResult result;
    StreamState state;
    state.on_event = on_event;
    std::string chunk;
    while (exchange.next(chunk, 100)) {
        if (!result.cancelled && ((cancelled && *cancelled && (*cancelled)()) || turn_cancelled())) {
            result.cancelled = true;
            exchange.cancel();
        }
        if (chunk.empty() || result.cancelled) {
            continue;
        }
        long status = exchange.status();
        if (on_event && status >= 200 && status < 300) {
            feed(state, chunk);
        } else if (!on_event || result.body.size() < error_body_limit) {
            result.body += chunk;
        }
    }
    result.status = exchange.status();
    if (!result.cancelled && on_event && !state.pending.empty() && result.status >= 200 && result.status < 300) {
        feed_line(state, state.pending);
        feed_line(state, "");
    }
    if (exchange.code() == CURLE_OK || result.cancelled) {
        result.reached = true;
    } else {
        result.transport_error = exchange.error();
    }
    return result;
}

}  // namespace

HttpResult http_post_stream(const std::string &url, const std::vector<std::string> &headers,
                            const std::string &payload, const SseHandler &on_event,
                            const std::function<bool()> &cancelled) {
    HttpCall call;
    call.url = url;
    call.headers = headers;
    call.post = true;
    call.body = payload;
    return perform(std::move(call), &on_event, &cancelled);
}

HttpResult http_get(const std::string &url, const std::vector<std::string> &headers,
                    long timeout_seconds) {
    HttpCall call;
    call.url = url;
    call.headers = headers;
    call.timeout_seconds = timeout_seconds;
    return perform(std::move(call), nullptr, nullptr);
}

HttpResult http_post(const std::string &url, const std::vector<std::string> &headers,
                     const std::string &body, long timeout_seconds) {
    HttpCall call;
    call.url = url;
    call.headers = headers;
    call.post = true;
    call.body = body;
    call.timeout_seconds = timeout_seconds;
    return perform(std::move(call), nullptr, nullptr);
}

AIError http_error(const HttpResult &result) {
    if (!result.reached) {
        return {AIError::Kind::Transport, result.transport_error, 0};
    }
    std::string detail;
    std::string code;
    nlohmann::json parsed = nlohmann::json::parse(result.body, nullptr, false);
    if (!parsed.is_discarded() && parsed.is_object() && parsed.contains("error")) {
        const nlohmann::json &error = parsed["error"];
        detail = error.is_object() ? error.value("message", "") : error.is_string() ? error.get<std::string>() : "";
        if (error.is_object() && error.contains("code") && error["code"].is_string()) {
            code = error["code"].get<std::string>();
        }
    }
    if (detail.empty()) {
        detail = result.body.substr(0, 300);
    }
    AIError out{AIError::Kind::Status, detail, result.status};
    out.code = code;
    return out;
}

}  // namespace harmony
