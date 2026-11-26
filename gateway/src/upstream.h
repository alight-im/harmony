// Calls to providers, many at once on one worker's loop: curl's multi
// interface driven by libuv, so a worker never blocks on the network. Each
// worker keeps its own connection pool, reused across requests and multiplexed
// over HTTP/2 where the provider allows it.
#ifndef HARMONY_GATEWAY_UPSTREAM_H
#define HARMONY_GATEWAY_UPSTREAM_H

#include <curl/curl.h>
#include <uv.h>

#include <functional>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

#include "keys.h"

namespace gateway {

enum class Flow { Consumed, Pause, Abort };

// What a call reports. Every method runs on the worker's loop, from inside
// curl; none may cancel its own transfer, only answer Abort.
class TransferHandler {
public:
    virtual ~TransferHandler() = default;
    // The final status line and headers. Answer false to abort.
    virtual bool on_response(long status, std::vector<Header> &headers) = 0;
    // A piece of the body. Pause leaves it unconsumed; it comes again after
    // `Upstream::resume`.
    virtual Flow on_data(std::string_view chunk) = 0;
    // The call is over; the transfer is freed right after this returns.
    virtual void on_done(CURLcode code, const std::string &error) = 0;
};

struct Outbound {
    std::string url;
    std::string method = "POST";
    std::vector<std::string> headers;
    std::string body;
    // 0 for a stream, which is only bounded by a stall of `idle_seconds`.
    long timeout_seconds = 0;
    long idle_seconds = 180;
};

struct Transfer;

class Upstream {
public:
    explicit Upstream(uv_loop_t *loop);
    ~Upstream();
    Upstream(const Upstream &) = delete;
    Upstream &operator=(const Upstream &) = delete;

    Transfer *start(Outbound request, TransferHandler *handler);
    // Stops a transfer from outside curl's callbacks; its handler hears nothing more.
    void cancel(Transfer *transfer);
    void resume(Transfer *transfer);
    void close();
    // Lets curl act on a socket that became ready, or on its timer.
    void drive_socket(curl_socket_t fd, int flags);

private:
    static int on_socket(CURL *easy, curl_socket_t fd, int action, void *self, void *context);
    static int on_timer(CURLM *multi, long timeout_ms, void *self);
    void finish_done();

    uv_loop_t *loop_;
    CURLM *multi_;
    uv_timer_t timer_;
    int running_ = 0;
    std::unordered_set<Transfer *> transfers_;
};

// A short call whose whole answer is wanted at once. `done` runs once, on the
// loop, with the status (0 when the call failed) and body.
using FetchDone = std::function<void(long status, const std::vector<Header> &headers, std::string &body,
                                     const std::string &error)>;
void fetch(Upstream &upstream, Outbound request, FetchDone done);

}  // namespace gateway

#endif
