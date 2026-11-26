// One /v1/responses call. Until the first provider answers with success the
// call can move on: to the provider's next key, then to the next provider that
// serves the model. After that the answer streams through, with backpressure
// from the client reaching all the way to the provider's socket.
#ifndef HARMONY_GATEWAY_EXCHANGE_H
#define HARMONY_GATEWAY_EXCHANGE_H

#include <memory>
#include <string>
#include <vector>

#include "catalog.h"
#include "dialect.h"
#include "http_server.h"
#include "sse.h"
#include "upstream.h"
#include "worker.h"

namespace gateway {

class Exchange : public Session, public TransferHandler {
public:
    Exchange(Worker &worker, Responder &connection, Request &request, std::vector<Target> targets, bool stream);
    ~Exchange() override;

    void begin();

    void on_drain() override;
    void on_abort() override;

    bool on_response(long status, std::vector<Header> &headers) override;
    Flow on_data(std::string_view chunk) override;
    void on_done(CURLcode code, const std::string &error) override;

private:
    // Starts the next call, or answers with the last error when none is left.
    void advance();
    bool try_next();
    void settle_failure(CURLcode code, const std::string &error);
    void complete();
    void give_up();
    void log(int status, std::string_view note) const;
    // Writes the request sent and the provider's raw answer to a file, for a
    // call that failed or ended with no output.
    void dump(std::string_view why) const;

    Worker &worker_;
    Responder &connection_;
    std::string body_;
    std::string method_;
    std::string path_;
    std::int64_t received_at_ = 0;
    // When the chosen upstream answered, sent its first byte, and its first
    // delta; zero until then.
    std::int64_t headers_at_ = 0;
    std::int64_t first_byte_at_ = 0;
    std::int64_t first_delta_at_ = 0;
    std::vector<Target> targets_;
    bool stream_ = false;

    std::size_t target_ = 0;
    std::vector<std::shared_ptr<Key>> keys_;
    std::size_t next_key_ = 0;
    bool keys_loaded_ = false;
    bool tried_cooling_ = false;
    int attempts_ = 0;

    std::shared_ptr<Key> key_;
    Transfer *transfer_ = nullptr;
    long status_ = 0;
    std::int64_t retry_after_ms_ = 0;
    bool committed_ = false;
    bool paused_ = false;
    std::string error_body_;
    // The current call as it went over the wire.
    std::string sent_url_;
    std::string sent_body_;
    std::string raw_headers_;
    std::string raw_body_;
    std::unique_ptr<Decoder> decoder_;
    // The API the current target speaks.
    Protocol protocol_ = Protocol::Chat;
    SseReader sse_;

    int last_status_ = 502;
    std::string last_message_ = "No provider could serve this model.";
    std::string last_code_ = "upstream_error";
};

}  // namespace gateway

#endif
