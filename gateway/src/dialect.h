// Speaking each provider's protocol. A client always speaks the Responses API;
// a dialect turns its request into one provider call, and a decoder turns the
// provider's event stream back into Responses events.
#ifndef HARMONY_GATEWAY_DIALECT_H
#define HARMONY_GATEWAY_DIALECT_H

#include <cstdint>
#include <memory>
#include <string>
#include <string_view>

#include "json.h"
#include "keys.h"
#include "response_builder.h"
#include "upstream.h"

namespace gateway {

struct Call {
    const ProviderSpec &spec;
    const Key &key;
    std::string model;
    // The model's largest output, or 0 when unknown.
    std::int64_t max_output = 0;
    Reasoning reasoning;
};

// Each builds the outbound request from a client's Responses request, or
// explains in `error` why the request cannot be sent.
bool build_responses(Element request, const Call &call, Outbound &out, std::string &error);
bool build_anthropic(Element request, const Call &call, Outbound &out, std::string &error);
bool build_chat(Element request, const Call &call, Outbound &out, std::string &error);

class Decoder {
public:
    virtual ~Decoder() = default;
    // One event of the provider's stream.
    virtual void event(std::string_view name, std::string_view data) = 0;
    // The provider closed the stream.
    virtual void end() = 0;
    virtual void fail(std::string_view code, std::string_view message) = 0;
    virtual bool ended() const = 0;
    virtual bool failed() const = 0;
    // The whole response, once ended.
    virtual const std::string &result() const = 0;
    virtual const Usage &usage() const = 0;
};

// With a null sink the decoder only builds the final response.
std::unique_ptr<Decoder> responses_decoder(std::string model, EventSink sink);
std::unique_ptr<Decoder> anthropic_decoder(std::string model, EventSink sink);
std::unique_ptr<Decoder> chat_decoder(std::string model, EventSink sink);

// Shared by the dialects.
simdjson::dom::parser &scratch_parser();
simdjson::dom::parser &event_parser();
std::string_view effort_of(Element request);
// Splits a `data:<mime>;base64,<payload>` URL.
bool split_data_url(std::string_view url, std::string_view &mime, std::string_view &payload);
// `text` as compact JSON when it is an object, else "{}".
std::string object_or_empty(std::string_view text);
// The text parts of a content value, joined.
std::string joined_text(Element content);

// Providers without freeform tools get a Responses "custom" tool (raw text
// matching a grammar, as Codex offers apply_patch) as a function taking that
// text in one `input` string. These give its description and schema, and the
// arguments a custom tool call becomes.
std::string custom_tool_description(Element tool);
extern const char *const custom_tool_parameters;
std::string custom_call_arguments(Element item);

// Decoders built on ResponseBuilder share this.
class BuiltDecoder : public Decoder {
public:
    BuiltDecoder(std::string model, EventSink sink) : builder_(std::move(model), std::move(sink)) {}
    void fail(std::string_view code, std::string_view message) override {
        failed_ = !builder_.ended() || failed_;
        builder_.fail(code, message);
    }
    bool ended() const override { return builder_.ended(); }
    bool failed() const override { return failed_; }
    const std::string &result() const override { return builder_.result(); }
    const Usage &usage() const override { return builder_.usage(); }

protected:
    ResponseBuilder builder_;
    bool failed_ = false;
};

}  // namespace gateway

#endif
