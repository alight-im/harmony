#include "upstream.h"

#include <cctype>
#include <cstdlib>

namespace gateway {

struct Transfer {
    Upstream *upstream = nullptr;
    CURL *easy = nullptr;
    curl_slist *headers = nullptr;
    Outbound request;
    TransferHandler *handler = nullptr;
    std::vector<Header> response_headers;
    long status = 0;
    bool responded = false;
    char error[CURL_ERROR_SIZE] = {0};

    ~Transfer() {
        if (easy) {
            curl_easy_cleanup(easy);
        }
        curl_slist_free_all(headers);
    }
};

namespace {

struct Poll {
    uv_poll_t handle;
    curl_socket_t fd;
    Upstream *upstream;
};

std::string_view trim(std::string_view text) {
    while (!text.empty() && std::isspace(static_cast<unsigned char>(text.front()))) {
        text.remove_prefix(1);
    }
    while (!text.empty() && std::isspace(static_cast<unsigned char>(text.back()))) {
        text.remove_suffix(1);
    }
    return text;
}

std::size_t on_header(char *data, std::size_t size, std::size_t count, void *user) {
    auto *transfer = static_cast<Transfer *>(user);
    std::size_t length = size * count;
    std::string_view line(data, length);
    if (line.rfind("HTTP/", 0) == 0) {
        std::size_t space = line.find(' ');
        transfer->status = space == std::string_view::npos ? 0 : std::atol(line.data() + space + 1);
        transfer->response_headers.clear();
        return length;
    }
    std::string_view trimmed = trim(line);
    if (trimmed.empty()) {
        if (transfer->status >= 200 && !transfer->responded) {
            transfer->responded = true;
            if (!transfer->handler->on_response(transfer->status, transfer->response_headers)) {
                return 0;
            }
        }
        return length;
    }
    std::size_t colon = trimmed.find(':');
    if (colon != std::string_view::npos) {
        Header header;
        header.name.assign(trimmed.substr(0, colon));
        for (char &c : header.name) {
            c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
        }
        header.value.assign(trim(trimmed.substr(colon + 1)));
        transfer->response_headers.push_back(std::move(header));
    }
    return length;
}

std::size_t on_write(char *data, std::size_t size, std::size_t count, void *user) {
    auto *transfer = static_cast<Transfer *>(user);
    std::size_t length = size * count;
    switch (transfer->handler->on_data(std::string_view(data, length))) {
    case Flow::Consumed:
        return length;
    case Flow::Pause:
        return CURL_WRITEFUNC_PAUSE;
    case Flow::Abort:
        return 0;
    }
    return 0;
}

void on_poll(uv_poll_t *handle, int status, int events) {
    auto *poll = static_cast<Poll *>(handle->data);
    int flags = 0;
    if (status < 0) {
        flags = CURL_CSELECT_ERR;
    } else {
        flags |= (events & UV_READABLE) ? CURL_CSELECT_IN : 0;
        flags |= (events & UV_WRITABLE) ? CURL_CSELECT_OUT : 0;
    }
    poll->upstream->drive_socket(poll->fd, flags);
}

}  // namespace

Upstream::Upstream(uv_loop_t *loop) : loop_(loop), multi_(curl_multi_init()) {
    uv_timer_init(loop_, &timer_);
    timer_.data = this;
    curl_multi_setopt(multi_, CURLMOPT_SOCKETFUNCTION, &Upstream::on_socket);
    curl_multi_setopt(multi_, CURLMOPT_SOCKETDATA, this);
    curl_multi_setopt(multi_, CURLMOPT_TIMERFUNCTION, &Upstream::on_timer);
    curl_multi_setopt(multi_, CURLMOPT_TIMERDATA, this);
    curl_multi_setopt(multi_, CURLMOPT_PIPELINING, CURLPIPE_MULTIPLEX);
    curl_multi_setopt(multi_, CURLMOPT_MAXCONNECTS, 512L);
}

Upstream::~Upstream() {
    close();
}

void Upstream::close() {
    if (!multi_) {
        return;
    }
    std::vector<Transfer *> open(transfers_.begin(), transfers_.end());
    for (Transfer *transfer : open) {
        cancel(transfer);
    }
    curl_multi_cleanup(multi_);
    multi_ = nullptr;
    uv_timer_stop(&timer_);
    uv_close(reinterpret_cast<uv_handle_t *>(&timer_), nullptr);
}

Transfer *Upstream::start(Outbound request, TransferHandler *handler) {
    auto *transfer = new Transfer();
    transfer->upstream = this;
    transfer->handler = handler;
    transfer->request = std::move(request);
    CURL *easy = curl_easy_init();
    transfer->easy = easy;
    for (const std::string &header : transfer->request.headers) {
        transfer->headers = curl_slist_append(transfer->headers, header.c_str());
    }
    transfer->headers = curl_slist_append(transfer->headers, "Expect:");
    const Outbound &out = transfer->request;
    curl_easy_setopt(easy, CURLOPT_URL, out.url.c_str());
    curl_easy_setopt(easy, CURLOPT_HTTPHEADER, transfer->headers);
    if (out.method == "GET") {
        curl_easy_setopt(easy, CURLOPT_HTTPGET, 1L);
    } else {
        curl_easy_setopt(easy, CURLOPT_POSTFIELDS, out.body.data());
        curl_easy_setopt(easy, CURLOPT_POSTFIELDSIZE_LARGE, static_cast<curl_off_t>(out.body.size()));
    }
    curl_easy_setopt(easy, CURLOPT_HEADERFUNCTION, on_header);
    curl_easy_setopt(easy, CURLOPT_HEADERDATA, transfer);
    curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, on_write);
    curl_easy_setopt(easy, CURLOPT_WRITEDATA, transfer);
    curl_easy_setopt(easy, CURLOPT_PRIVATE, transfer);
    curl_easy_setopt(easy, CURLOPT_ERRORBUFFER, transfer->error);
    curl_easy_setopt(easy, CURLOPT_NOSIGNAL, 1L);
    // HTTP/3 where libcurl has it; curl races it against HTTP/2 over TCP and
    // keeps whichever connects.
    static const long version = (curl_version_info(CURLVERSION_NOW)->features & CURL_VERSION_HTTP3)
                                    ? CURL_HTTP_VERSION_3
                                    : CURL_HTTP_VERSION_2TLS;
    curl_easy_setopt(easy, CURLOPT_HTTP_VERSION, version);
    curl_easy_setopt(easy, CURLOPT_PIPEWAIT, 1L);
    curl_easy_setopt(easy, CURLOPT_TCP_KEEPALIVE, 1L);
    curl_easy_setopt(easy, CURLOPT_TCP_NODELAY, 1L);
    curl_easy_setopt(easy, CURLOPT_CONNECTTIMEOUT, 30L);
    curl_easy_setopt(easy, CURLOPT_BUFFERSIZE, 64L * 1024);
    curl_easy_setopt(easy, CURLOPT_DNS_CACHE_TIMEOUT, 300L);
    if (out.timeout_seconds > 0) {
        curl_easy_setopt(easy, CURLOPT_TIMEOUT, out.timeout_seconds);
    }
    curl_easy_setopt(easy, CURLOPT_LOW_SPEED_LIMIT, 1L);
    curl_easy_setopt(easy, CURLOPT_LOW_SPEED_TIME, out.idle_seconds);
    transfers_.insert(transfer);
    curl_multi_add_handle(multi_, easy);
    return transfer;
}

void Upstream::cancel(Transfer *transfer) {
    if (!transfer || !transfers_.erase(transfer)) {
        return;
    }
    curl_multi_remove_handle(multi_, transfer->easy);
    delete transfer;
}

void Upstream::resume(Transfer *transfer) {
    if (transfer && transfers_.count(transfer)) {
        curl_easy_pause(transfer->easy, CURLPAUSE_CONT);
    }
}

int Upstream::on_socket(CURL *, curl_socket_t fd, int action, void *self, void *context) {
    auto *upstream = static_cast<Upstream *>(self);
    auto *poll = static_cast<Poll *>(context);
    if (action == CURL_POLL_REMOVE) {
        if (poll) {
            uv_poll_stop(&poll->handle);
            uv_close(reinterpret_cast<uv_handle_t *>(&poll->handle),
                     [](uv_handle_t *handle) { delete static_cast<Poll *>(handle->data); });
            curl_multi_assign(upstream->multi_, fd, nullptr);
        }
        return 0;
    }
    if (!poll) {
        poll = new Poll();
        poll->fd = fd;
        poll->upstream = upstream;
        uv_poll_init_socket(upstream->loop_, &poll->handle, fd);
        poll->handle.data = poll;
        curl_multi_assign(upstream->multi_, fd, poll);
    }
    int events = 0;
    events |= (action == CURL_POLL_IN || action == CURL_POLL_INOUT) ? UV_READABLE : 0;
    events |= (action == CURL_POLL_OUT || action == CURL_POLL_INOUT) ? UV_WRITABLE : 0;
    uv_poll_start(&poll->handle, events, on_poll);
    return 0;
}

int Upstream::on_timer(CURLM *, long timeout_ms, void *self) {
    auto *upstream = static_cast<Upstream *>(self);
    if (timeout_ms < 0) {
        uv_timer_stop(&upstream->timer_);
        return 0;
    }
    uv_timer_start(
        &upstream->timer_,
        [](uv_timer_t *timer) {
            static_cast<Upstream *>(timer->data)->drive_socket(CURL_SOCKET_TIMEOUT, 0);
        },
        static_cast<std::uint64_t>(timeout_ms), 0);
    return 0;
}

void Upstream::drive_socket(curl_socket_t fd, int flags) {
    if (!multi_) {
        return;
    }
    curl_multi_socket_action(multi_, fd, flags, &running_);
    finish_done();
}

void Upstream::finish_done() {
    int left = 0;
    while (CURLMsg *message = curl_multi_info_read(multi_, &left)) {
        if (message->msg != CURLMSG_DONE) {
            continue;
        }
        Transfer *transfer = nullptr;
        curl_easy_getinfo(message->easy_handle, CURLINFO_PRIVATE, &transfer);
        CURLcode code = message->data.result;
        curl_multi_remove_handle(multi_, message->easy_handle);
        if (!transfer || !transfers_.erase(transfer)) {
            continue;
        }
        std::string error = transfer->error[0] ? transfer->error : curl_easy_strerror(code);
        TransferHandler *handler = transfer->handler;
        delete transfer;
        handler->on_done(code, error);
    }
}

namespace {

class Fetch : public TransferHandler {
public:
    explicit Fetch(FetchDone done) : done_(std::move(done)) {}

    bool on_response(long status, std::vector<Header> &headers) override {
        status_ = status;
        headers_ = headers;
        return true;
    }

    Flow on_data(std::string_view chunk) override {
        if (body_.size() + chunk.size() > max_body) {
            return Flow::Abort;
        }
        body_.append(chunk);
        return Flow::Consumed;
    }

    void on_done(CURLcode code, const std::string &error) override {
        done_(code == CURLE_OK ? status_ : 0, headers_, body_, code == CURLE_OK ? std::string() : error);
        delete this;
    }

private:
    static constexpr std::size_t max_body = 16u << 20;
    FetchDone done_;
    long status_ = 0;
    std::vector<Header> headers_;
    std::string body_;
};

}  // namespace

void fetch(Upstream &upstream, Outbound request, FetchDone done) {
    if (request.timeout_seconds == 0) {
        request.timeout_seconds = 15;
    }
    upstream.start(std::move(request), new Fetch(std::move(done)));
}

}  // namespace gateway
