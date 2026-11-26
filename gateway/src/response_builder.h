// A Responses API answer assembled from another protocol's stream. It emits
// the same events OpenAI would, in order, and keeps each finished output item
// so the whole response can be written when the stream ends.
#ifndef HARMONY_GATEWAY_RESPONSE_BUILDER_H
#define HARMONY_GATEWAY_RESPONSE_BUILDER_H

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace gateway {

struct Usage {
    std::int64_t input = 0;
    std::int64_t cached = 0;
    std::int64_t output = 0;
    std::int64_t reasoning = 0;
    bool known = false;

    void write(std::string &out) const;
};

std::string random_id(std::string_view prefix);

// Writes one event; `data` is the JSON payload.
using EventSink = std::function<void(std::string_view name, std::string_view data)>;

class ResponseBuilder {
public:
    // With no sink, only the final response is built.
    ResponseBuilder(std::string model, EventSink sink);

    void start();
    void set_model(std::string_view model) { model_.assign(model); }
    void reasoning(std::string_view text);
    // Signed or opaque reasoning the provider needs back on the next turn.
    void reasoning_secret(std::string_view encrypted);
    void text(std::string_view text);
    void call(std::string_view call_id, std::string_view name);
    void call_arguments(std::string_view text);
    void close_item();

    Usage &usage() { return usage_; }
    const Usage &usage() const { return usage_; }
    // Ends the stream as completed, or incomplete for a non-empty reason.
    void finish(std::string_view incomplete_reason = {});
    void fail(std::string_view code, std::string_view message);

    bool started() const { return started_; }
    bool ended() const { return ended_; }
    // The final response object.
    const std::string &result() const { return result_; }

private:
    enum class Open { None, Reasoning, Message, Call };

    void emit(std::string_view name, std::string &payload);
    std::string envelope(std::string_view status, std::string_view extra) const;
    void open(Open kind);

    std::string model_;
    EventSink sink_;
    std::string id_;
    std::int64_t created_ = 0;
    std::int64_t sequence_ = 0;
    bool started_ = false;
    bool ended_ = false;
    Open open_ = Open::None;
    std::string item_id_;
    std::string buffer_;
    std::string secret_;
    std::string call_id_;
    std::string call_name_;
    std::vector<std::string> items_;
    Usage usage_;
    std::string result_;
};

}  // namespace gateway

#endif
