#include "http_client.h"

#include <sys/socket.h>

#include <chrono>
#include <deque>
#include <thread>

#include "harmony/paths.h"

namespace harmony {
namespace {

bool local_https(const std::string &url) {
    for (const char *prefix : {"https://localhost:", "https://localhost/", "https://127.0.0.1:",
                               "https://127.0.0.1/", "https://[::1]:", "https://[::1]/"}) {
        if (url.rfind(prefix, 0) == 0) {
            return true;
        }
    }
    return false;
}

// The gateway's self-signed certificate, trusted for local calls only.
const std::string &gateway_certificate() {
    static const std::string path = harmony_directory() + "/gateway-cert.pem";
    return path;
}

}  // namespace

class HttpClient {
public:
    static HttpClient &shared() {
        // Never destroyed: calls may still be running while the process exits.
        static HttpClient *client = new HttpClient();
        return *client;
    }

    void submit(HttpExchange *exchange) {
        {
            std::lock_guard lock(mutex_);
            incoming_.push_back(exchange);
        }
        curl_multi_wakeup(multi_);
    }

    void wake() { curl_multi_wakeup(multi_); }

private:
    HttpClient() : multi_(curl_multi_init()) {
        curl_multi_setopt(multi_, CURLMOPT_PIPELINING, CURLPIPE_MULTIPLEX);
        curl_multi_setopt(multi_, CURLMOPT_MAX_CONCURRENT_STREAMS, 1000L);
        curl_multi_setopt(multi_, CURLMOPT_MAXCONNECTS, 64L);
        std::thread([this] { run(); }).detach();
    }

    void run() {
        int running = 0;
        for (;;) {
            std::deque<HttpExchange *> added;
            {
                std::lock_guard lock(mutex_);
                added.swap(incoming_);
            }
            for (HttpExchange *exchange : added) {
                curl_multi_add_handle(multi_, exchange->easy_);
            }
            curl_multi_perform(multi_, &running);
            int left = 0;
            while (CURLMsg *message = curl_multi_info_read(multi_, &left)) {
                if (message->msg != CURLMSG_DONE) {
                    continue;
                }
                HttpExchange *exchange = nullptr;
                curl_easy_getinfo(message->easy_handle, CURLINFO_PRIVATE, &exchange);
                CURLcode code = message->data.result;
                curl_multi_remove_handle(multi_, message->easy_handle);
                {
                    std::lock_guard lock(exchange->mutex_);
                    curl_easy_getinfo(exchange->easy_, CURLINFO_RESPONSE_CODE, &exchange->status_);
                    exchange->code_ = code;
                    exchange->done_ = true;
                }
                exchange->ready_.notify_all();
            }
            curl_multi_poll(multi_, nullptr, 0, 1000, nullptr);
        }
    }

    CURLM *multi_;
    std::mutex mutex_;
    std::deque<HttpExchange *> incoming_;
};

namespace {

std::size_t on_bytes(char *data, std::size_t size, std::size_t count, void *user) {
    auto *exchange = static_cast<HttpExchange *>(user);
    if (exchange->aborted()) {
        return 0;
    }
    exchange->deliver(data, size * count);
    return size * count;
}

// A burst of answers over one QUIC connection overflows the default
// datagram buffer, and every lost packet waits on a resend.
int on_socket_options(void *, curl_socket_t fd, curlsocktype) {
    int size = 8 << 20;
    setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, sizeof(size));
    return CURL_SOCKOPT_OK;
}

int on_progress(void *user, curl_off_t, curl_off_t, curl_off_t, curl_off_t) {
    return static_cast<HttpExchange *>(user)->aborted() ? 1 : 0;
}

}  // namespace

HttpExchange::HttpExchange(HttpCall call) : call_(std::move(call)), easy_(curl_easy_init()) {
    if (!easy_) {
        done_ = true;
        code_ = CURLE_FAILED_INIT;
        return;
    }
    for (const std::string &header : call_.headers) {
        header_list_ = curl_slist_append(header_list_, header.c_str());
    }
    header_list_ = curl_slist_append(header_list_, "Expect:");
    curl_easy_setopt(easy_, CURLOPT_URL, call_.url.c_str());
    curl_easy_setopt(easy_, CURLOPT_HTTPHEADER, header_list_);
    if (call_.post) {
        curl_easy_setopt(easy_, CURLOPT_POSTFIELDS, call_.body.data());
        curl_easy_setopt(easy_, CURLOPT_POSTFIELDSIZE_LARGE, static_cast<curl_off_t>(call_.body.size()));
    }
    curl_easy_setopt(easy_, CURLOPT_WRITEFUNCTION, on_bytes);
    curl_easy_setopt(easy_, CURLOPT_WRITEDATA, this);
    curl_easy_setopt(easy_, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(easy_, CURLOPT_XFERINFOFUNCTION, on_progress);
    curl_easy_setopt(easy_, CURLOPT_XFERINFODATA, this);
    curl_easy_setopt(easy_, CURLOPT_SOCKOPTFUNCTION, on_socket_options);
    curl_easy_setopt(easy_, CURLOPT_PRIVATE, this);
    curl_easy_setopt(easy_, CURLOPT_ERRORBUFFER, error_);
    curl_easy_setopt(easy_, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(easy_, CURLOPT_ACCEPT_ENCODING, "");
    curl_easy_setopt(easy_, CURLOPT_CONNECTTIMEOUT, 20L);
    curl_easy_setopt(easy_, CURLOPT_TCP_KEEPALIVE, 1L);
    curl_easy_setopt(easy_, CURLOPT_PIPEWAIT, 1L);
    curl_easy_setopt(easy_, CURLOPT_LOW_SPEED_LIMIT, 1L);
    curl_easy_setopt(easy_, CURLOPT_LOW_SPEED_TIME, call_.idle_seconds);
    if (call_.timeout_seconds > 0) {
        curl_easy_setopt(easy_, CURLOPT_TIMEOUT, call_.timeout_seconds);
    }
    static const bool http3 = curl_version_info(CURLVERSION_NOW)->features & CURL_VERSION_HTTP3;
    if (local_https(call_.url)) {
        curl_easy_setopt(easy_, CURLOPT_CAINFO, gateway_certificate().c_str());
        curl_easy_setopt(easy_, CURLOPT_HTTP_VERSION, http3 ? CURL_HTTP_VERSION_3ONLY : CURL_HTTP_VERSION_2TLS);
    } else {
        curl_easy_setopt(easy_, CURLOPT_HTTP_VERSION, http3 ? CURL_HTTP_VERSION_3 : CURL_HTTP_VERSION_2TLS);
    }
    HttpClient::shared().submit(this);
}

HttpExchange::~HttpExchange() {
    if (easy_) {
        cancel();
        std::unique_lock lock(mutex_);
        ready_.wait(lock, [this] { return done_; });
        curl_easy_cleanup(easy_);
    }
    curl_slist_free_all(header_list_);
}

void HttpExchange::deliver(const char *data, std::size_t length) {
    {
        std::lock_guard lock(mutex_);
        if (status_ == 0) {
            curl_easy_getinfo(easy_, CURLINFO_RESPONSE_CODE, &status_);
        }
        inbox_.append(data, length);
    }
    ready_.notify_all();
}

bool HttpExchange::next(std::string &chunk, int wait_ms) {
    chunk.clear();
    std::unique_lock lock(mutex_);
    ready_.wait_for(lock, std::chrono::milliseconds(wait_ms), [this] { return done_ || !inbox_.empty(); });
    chunk.swap(inbox_);
    return !done_ || !chunk.empty();
}

void HttpExchange::cancel() {
    if (!aborted_.exchange(true)) {
        HttpClient::shared().wake();
    }
}

long HttpExchange::status() const {
    std::lock_guard lock(mutex_);
    return status_;
}

CURLcode HttpExchange::code() const {
    std::lock_guard lock(mutex_);
    return code_;
}

std::string HttpExchange::error() const {
    std::lock_guard lock(mutex_);
    return error_[0] ? std::string(error_) : std::string(curl_easy_strerror(code_));
}

}  // namespace harmony
