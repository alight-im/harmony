#ifndef HARMONY_HTTP_CLIENT_H
#define HARMONY_HTTP_CLIENT_H

// Every outgoing call shares one curl multi handle, run by one thread. Calls to
// the same host share a connection: many sessions to the Harmony gateway ride
// one QUIC connection as separate HTTP/3 streams, with no setup per request.
// A caller blocks on its call and reads the answer on its own thread.

#include <curl/curl.h>

#include <atomic>
#include <condition_variable>
#include <mutex>
#include <string>
#include <vector>

namespace harmony {

struct HttpCall {
    std::string url;
    std::vector<std::string> headers;
    bool post = false;
    std::string body;
    long timeout_seconds = 0;
    // A silent connection for this long is a stall.
    long idle_seconds = 120;
};

class HttpExchange {
public:
    explicit HttpExchange(HttpCall call);
    ~HttpExchange();
    HttpExchange(const HttpExchange &) = delete;
    HttpExchange &operator=(const HttpExchange &) = delete;

    // Waits up to `wait_ms` for bytes. Answers false once the call is over and
    // nothing is left; `chunk` then holds nothing.
    bool next(std::string &chunk, int wait_ms);
    // Stops the call; `next` reports it over soon after.
    void cancel();

    long status() const;
    CURLcode code() const;
    std::string error() const;

    // For the client thread.
    bool aborted() const { return aborted_.load(); }
    void deliver(const char *data, std::size_t length);

private:
    friend class HttpClient;

    HttpCall call_;
    CURL *easy_ = nullptr;
    curl_slist *header_list_ = nullptr;
    mutable std::mutex mutex_;
    std::condition_variable ready_;
    std::string inbox_;
    long status_ = 0;
    bool done_ = false;
    CURLcode code_ = CURLE_OK;
    std::atomic<bool> aborted_{false};
    char error_[CURL_ERROR_SIZE] = {0};
};

}  // namespace harmony

#endif
