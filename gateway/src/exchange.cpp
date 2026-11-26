#include "exchange.h"

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>

#include "models_dev.h"
#include "opencode.h"

namespace gateway {
namespace {

constexpr std::size_t max_error_body = 64 * 1024;
constexpr std::int64_t rate_limit_cooldown_ms = 30 * 1000;
constexpr std::int64_t auth_cooldown_ms = 5 * 60 * 1000;
constexpr std::int64_t overload_cooldown_ms = 3 * 1000;

simdjson::dom::parser &request_parser() {
    static thread_local simdjson::dom::parser parser;
    return parser;
}

// The message in a provider's error body.
std::string upstream_message(std::string_view body) {
    Element root;
    bool parsed = scratch_parser().parse(body).get(root) == simdjson::SUCCESS;
    if (parsed && root.is_array() && root.get_array().size() > 0) {
        root = root.get_array().at(0).value_unsafe();
    }
    if (parsed && root.is_object()) {
        Element error;
        if (member(root, "error", error)) {
            if (is_string(error)) {
                return std::string(error.get_string().value_unsafe());
            }
            if (std::string_view message = text(error, "message"); !message.empty()) {
                return std::string(message);
            }
        }
        if (std::string_view message = text(root, "message"); !message.empty()) {
            return std::string(message);
        }
        if (std::string_view message = text(root, "detail"); !message.empty()) {
            return std::string(message);
        }
    }
    std::string out;
    for (char c : body.substr(0, 300)) {
        bool space = c == '\n' || c == '\r' || c == '\t' || c == ' ';
        if (!space || (!out.empty() && out.back() != ' ')) {
            out += space ? ' ' : c;
        }
    }
    while (!out.empty() && out.back() == ' ') {
        out.pop_back();
    }
    return out;
}

std::string error_json(std::string_view message, std::string_view type, std::string_view code) {
    std::string out = "{\"error\":{\"message\":";
    append_string(out, message);
    out += ",\"type\":";
    append_string(out, type);
    out += ",\"code\":";
    append_string(out, code);
    return out + "}}";
}

std::unique_ptr<Decoder> decoder_for(Protocol protocol, std::string model, EventSink sink) {
    switch (protocol) {
    case Protocol::Responses:
        return responses_decoder(std::move(model), std::move(sink));
    case Protocol::Anthropic:
        return anthropic_decoder(std::move(model), std::move(sink));
    case Protocol::Chat:
        break;
    }
    return chat_decoder(std::move(model), std::move(sink));
}

bool build_for(Protocol protocol, Element request, const Call &call, Outbound &out, std::string &error) {
    switch (protocol) {
    case Protocol::Responses:
        return build_responses(request, call, out, error);
    case Protocol::Anthropic:
        return build_anthropic(request, call, out, error);
    case Protocol::Chat:
        break;
    }
    return build_chat(request, call, out, error);
}

}  // namespace

Exchange::Exchange(Worker &worker, Responder &connection, Request &request, std::vector<Target> targets,
                   bool stream)
    : worker_(worker), connection_(connection), body_(std::move(request.body)), method_(request.method),
      path_(request.path), received_at_(request.received_at), targets_(std::move(targets)), stream_(stream) {}

Exchange::~Exchange() {
    if (transfer_) {
        worker_.upstream().cancel(transfer_);
    }
}

void Exchange::begin() {
    worker_.touch_catalog();
    advance();
}

void Exchange::advance() {
    while (!try_next()) {
        if (target_ < targets_.size()) {
            continue;
        }
        // Every key was cooling down: try the one that recovers soonest on each
        // provider rather than refuse outright.
        if (attempts_ == 0 && !tried_cooling_) {
            tried_cooling_ = true;
            target_ = 0;
            keys_loaded_ = false;
            continue;
        }
        give_up();
        return;
    }
}

bool Exchange::try_next() {
    if (target_ >= targets_.size()) {
        return false;
    }
    const Target &target = targets_[target_];
    if (!keys_loaded_) {
        keys_ = target.provider->rotation();
        next_key_ = 0;
        keys_loaded_ = true;
    }
    bool exhausted = next_key_ >= keys_.size() || (tried_cooling_ && next_key_ > 0);
    std::shared_ptr<Key> key = exhausted ? nullptr : keys_[next_key_++];
    if (!key || (!tried_cooling_ && !key->available(now_ms()))) {
        ++target_;
        keys_loaded_ = false;
        return false;
    }

    Element root;
    if (request_parser().parse(body_).get(root) != simdjson::SUCCESS) {
        target_ = targets_.size();
        return false;
    }
    const ProviderSpec &spec = target.provider->spec;
    const Catalog &catalog = worker_.shared().catalog;
    Call call{spec, *key, target.model, catalog.max_output(spec.name, target.model),
              catalog.reasoning(spec.name, target.model)};
    protocol_ = spec.protocol;
    if (spec.mixed_protocols) {
        protocol_ = models_dev_protocol(spec, target.model).value_or(spec.protocol);
    }
    Outbound out;
    std::string error;
    if (!build_for(protocol_, root, call, out, error)) {
        last_status_ = 400;
        last_code_ = "invalid_request";
        last_message_ = error;
        ++target_;
        keys_loaded_ = false;
        return false;
    }

    if (spec.opencode_client) {
        opencode_client(protocol_, root, target.model, out);
    }

    key_ = std::move(key);
    status_ = 0;
    retry_after_ms_ = 0;
    committed_ = false;
    paused_ = false;
    error_body_.clear();
    sse_ = SseReader();
    ++attempts_;
    headers_at_ = first_byte_at_ = first_delta_at_ = 0;
    EventSink sink;
    if (stream_) {
        sink = [this](std::string_view name, std::string_view data) {
            if (first_delta_at_ == 0 && name.ends_with(".delta")) {
                first_delta_at_ = now_ms();
            }
            std::string frame;
            frame.reserve(name.size() + data.size() + 16);
            frame += "event: ";
            frame += name;
            frame += "\ndata: ";
            frame += data;
            frame += "\n\n";
            connection_.send(frame);
        };
    }
    decoder_ = decoder_for(protocol_, target.model, std::move(sink));
    sent_url_ = out.url;
    sent_body_ = out.body;
    raw_headers_.clear();
    raw_body_.clear();
    transfer_ = worker_.upstream().start(std::move(out), this);
    return true;
}

bool Exchange::on_response(long status, std::vector<Header> &headers) {
    status_ = status;
    headers_at_ = now_ms();
    for (const Header &header : headers) {
        raw_headers_ += header.name + ": " + header.value + "\n";
    }
    if (protocol_ == Protocol::Anthropic) {
        key_->observe(headers, "anthropic-ratelimit-unified-");
    }
    for (const Header &header : headers) {
        if (header.name == "retry-after-ms") {
            retry_after_ms_ = std::atoll(header.value.c_str());
        } else if (header.name == "retry-after" && retry_after_ms_ == 0) {
            retry_after_ms_ = std::atoll(header.value.c_str()) * 1000;
        }
    }
    if (status >= 200 && status < 300) {
        committed_ = true;
        key_->succeeded();
        if (stream_) {
            connection_.open_stream(200, "text/event-stream");
        }
    }
    return true;
}

Flow Exchange::on_data(std::string_view chunk) {
    // A paused chunk comes again after resume; take it only once it is consumed.
    if (!committed_ || !(stream_ && connection_.congested())) {
        raw_body_.append(chunk);
    }
    if (!committed_) {
        if (error_body_.size() < max_error_body) {
            error_body_.append(chunk.substr(0, max_error_body - error_body_.size()));
        }
        return Flow::Consumed;
    }
    if (first_byte_at_ == 0) {
        first_byte_at_ = now_ms();
    }
    if (!connection_.open()) {
        return Flow::Abort;
    }
    if (stream_ && connection_.congested()) {
        paused_ = true;
        connection_.wait_for_drain();
        return Flow::Pause;
    }
    sse_.feed(chunk, [this](std::string_view name, std::string_view data) {
        decoder_->event(name, data);
        return true;
    });
    return Flow::Consumed;
}

void Exchange::on_drain() {
    if (paused_ && transfer_) {
        paused_ = false;
        worker_.upstream().resume(transfer_);
    }
}

void Exchange::on_abort() {
    if (transfer_) {
        worker_.upstream().cancel(transfer_);
        transfer_ = nullptr;
    }
    log(499, "client left");
}

void Exchange::on_done(CURLcode code, const std::string &error) {
    transfer_ = nullptr;
    if (committed_) {
        sse_.flush([this](std::string_view name, std::string_view data) {
            decoder_->event(name, data);
            return true;
        });
        if (code != CURLE_OK && !decoder_->ended()) {
            decoder_->fail("upstream_error", "The connection to the provider broke: " + error);
        }
        decoder_->end();
        if (decoder_->failed()) {
            dump("failed");
        } else if (first_delta_at_ == 0 && decoder_->usage().output == 0) {
            dump("empty");
        }
        complete();
        return;
    }
    dump(status_ == 0 ? "unreachable" : "status-" + std::to_string(status_));
    settle_failure(code, error);
    advance();
}

void Exchange::settle_failure(CURLcode code, const std::string &error) {
    const std::string &provider = targets_[target_].provider->spec.name;
    if (code != CURLE_OK && status_ == 0) {
        last_status_ = 502;
        last_code_ = "upstream_unreachable";
        last_message_ = provider + " could not be reached: " + error;
        log(0, last_message_);
        ++target_;
        keys_loaded_ = false;
        return;
    }
    last_status_ = static_cast<int>(status_);
    last_message_ = upstream_message(error_body_);
    if (last_message_.empty()) {
        last_message_ = provider + " answered " + std::to_string(status_);
    }
    if (status_ == 429) {
        last_code_ = "rate_limited";
        key_->cool_down(retry_after_ms_ > 0 ? retry_after_ms_ : rate_limit_cooldown_ms);
    } else if (status_ == 401 || status_ == 403) {
        last_code_ = "provider_auth";
        key_->cool_down(auth_cooldown_ms);
        worker_.shared().registry.refresh_soon(key_);
    } else if (status_ >= 500) {
        last_code_ = "upstream_error";
        key_->cool_down(retry_after_ms_ > 0 ? retry_after_ms_ : overload_cooldown_ms);
    } else {
        last_code_ = "invalid_request";
    }
    log(static_cast<int>(status_), last_message_);
    if (last_code_ == "invalid_request") {
        // The request itself was refused; another key would be refused too.
        ++target_;
        keys_loaded_ = false;
    }
}

void Exchange::give_up() {
    int status = last_status_ >= 400 && last_status_ < 500 && last_status_ != 401 && last_status_ != 403
                     ? last_status_
                     : 502;
    std::string_view type = status == 429 ? "rate_limit_error" : status < 500 ? "invalid_request_error" : "api_error";
    connection_.reply_json(status, error_json(last_message_, type, last_code_));
}

void Exchange::complete() {
    if (stream_) {
        connection_.close_stream();
    } else if (decoder_->failed()) {
        std::string message = "The provider failed to finish the response.";
        Element root;
        Element error;
        if (scratch_parser().parse(decoder_->result()).get(root) == simdjson::SUCCESS &&
            member(root, "error", error)) {
            message = std::string(text(error, "message", message));
        }
        connection_.reply_json(502, error_json(message, "api_error", "upstream_error"));
    } else {
        connection_.reply_json(200, decoder_->result());
    }
    log(decoder_->failed() ? 502 : 200, {});
}

void Exchange::dump(std::string_view why) const {
    std::string dir;
    if (const char *home = std::getenv("HOME")) {
        dir = std::string(home) + "/.harmony/logs/failed";
    } else {
        return;
    }
    std::error_code code;
    std::filesystem::create_directories(dir, code);
    const Target *target = target_ < targets_.size() ? &targets_[target_] : nullptr;
    std::string name = std::to_string(now_ms()) + "-" + (target ? target->provider->spec.name : "unknown") + "-" +
                       std::string(why) + ".txt";
    std::ofstream out(dir + "/" + name, std::ios::binary);
    if (!out) {
        return;
    }
    out << "POST " << sent_url_ << "\n";
    out << "model: " << (target ? target->model : "-") << "\n";
    out << "key: " << (key_ ? key_->id() : "-") << "\n\n";
    out << "=== request body ===\n" << sent_body_ << "\n\n";
    out << "=== response " << status_ << " ===\n" << raw_headers_ << "\n";
    out << raw_body_;
    std::fprintf(stderr, "harmony-gateway: saved %s call to %s/%s\n", std::string(why).c_str(), dir.c_str(),
                 name.c_str());
}

void Exchange::log(int status, std::string_view note) const {
    const Target *target = target_ < targets_.size() ? &targets_[target_] : nullptr;
    const Usage *usage = decoder_ ? &decoder_->usage() : nullptr;
    auto since = [this](std::int64_t at) { return static_cast<long long>(at ? at - received_at_ : -1); };
    std::fprintf(stderr,
                 "harmony-gateway: %s %s %d %s:%s key=%s %lldms headers=%lldms first_byte=%lldms "
                 "first_delta=%lldms in=%lld cached=%lld out=%lld%s%.*s\n",
                 method_.c_str(), path_.c_str(), status, target ? target->provider->spec.name.c_str() : "-",
                 target ? target->model.c_str() : "-", key_ ? key_->id().c_str() : "-",
                 static_cast<long long>(now_ms() - received_at_), since(headers_at_), since(first_byte_at_),
                 since(first_delta_at_), static_cast<long long>(usage && usage->known ? usage->input : 0),
                 static_cast<long long>(usage && usage->known ? usage->cached : 0),
                 static_cast<long long>(usage && usage->known ? usage->output : 0), note.empty() ? "" : " ",
                 static_cast<int>(std::min<std::size_t>(note.size(), 300)), note.data());
}

}  // namespace gateway
