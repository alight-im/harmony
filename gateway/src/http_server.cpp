#include "http_server.h"

#include <cctype>
#include <cstdio>

namespace gateway {
namespace {

constexpr std::size_t max_body = 64u << 20;
constexpr std::size_t max_head = 64u << 10;
constexpr std::size_t max_pending_input = 1u << 20;
constexpr std::uint64_t idle_ms = 120 * 1000;

struct WriteRequest {
    uv_write_t request;
    std::string data;
    std::weak_ptr<Connection> connection;
};

const char *reason(int status) {
    switch (status) {
    case 200: return "OK";
    case 400: return "Bad Request";
    case 401: return "Unauthorized";
    case 403: return "Forbidden";
    case 404: return "Not Found";
    case 405: return "Method Not Allowed";
    case 408: return "Request Timeout";
    case 413: return "Payload Too Large";
    case 429: return "Too Many Requests";
    case 500: return "Internal Server Error";
    case 502: return "Bad Gateway";
    case 503: return "Service Unavailable";
    case 504: return "Gateway Timeout";
    default: return "Unknown";
    }
}

Connection *owner(llhttp_t *parser) {
    return static_cast<Connection *>(parser->data);
}

int hex_value(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

std::string url_decode(std::string_view text) {
    std::string out;
    out.reserve(text.size());
    for (std::size_t index = 0; index < text.size(); ++index) {
        char c = text[index];
        if (c == '+') {
            out += ' ';
        } else if (c == '%' && index + 2 < text.size() && hex_value(text[index + 1]) >= 0 &&
                   hex_value(text[index + 2]) >= 0) {
            out += static_cast<char>(hex_value(text[index + 1]) * 16 + hex_value(text[index + 2]));
            index += 2;
        } else {
            out += c;
        }
    }
    return out;
}

}  // namespace

std::string_view Request::header(std::string_view name) const {
    for (const Header &header : headers) {
        if (header.name == name) {
            return header.value;
        }
    }
    return {};
}

std::string Request::query_param(std::string_view name) const {
    std::string_view rest(query);
    while (!rest.empty()) {
        std::size_t amp = rest.find('&');
        std::string_view pair = rest.substr(0, amp);
        rest = amp == std::string_view::npos ? std::string_view() : rest.substr(amp + 1);
        std::size_t eq = pair.find('=');
        if (url_decode(pair.substr(0, eq)) == name) {
            return eq == std::string_view::npos ? std::string() : url_decode(pair.substr(eq + 1));
        }
    }
    return {};
}

const llhttp_settings_t &Connection::settings() {
    static const llhttp_settings_t value = [] {
        llhttp_settings_t s;
        llhttp_settings_init(&s);
        s.on_url = &Connection::on_url;
        s.on_header_field = &Connection::on_header_field;
        s.on_header_value = &Connection::on_header_value;
        s.on_header_value_complete = &Connection::on_header_value_complete;
        s.on_body = &Connection::on_body;
        s.on_message_complete = &Connection::on_message_complete;
        return s;
    }();
    return value;
}

Connection::Connection(Server &server) : server_(server) {
    llhttp_init(&parser_, HTTP_REQUEST, &settings());
    parser_.data = this;
}

Connection::~Connection() = default;

void Connection::start() {
    self_ = shared_from_this();
    server_.connections_.insert(this);
    open_handles_ = 2;
    tcp_.data = this;
    idle_.data = this;
    uv_tcp_nodelay(&tcp_, 1);
    uv_timer_init(server_.loop_, &idle_);
    start_reading();
    arm_idle();
}

void Connection::start_reading() {
    reading_ = true;
    uv_read_start(
        reinterpret_cast<uv_stream_t *>(&tcp_),
        [](uv_handle_t *, std::size_t, uv_buf_t *buf) {
            static thread_local char buffer[64 * 1024];
            *buf = uv_buf_init(buffer, sizeof(buffer));
        },
        [](uv_stream_t *stream, ssize_t count, const uv_buf_t *buf) {
            auto *connection = static_cast<Connection *>(stream->data);
            if (count < 0) {
                connection->close();
            } else if (count > 0) {
                connection->received(buf->base, static_cast<std::size_t>(count));
            }
        });
}

void Connection::arm_idle() {
    if (closing_) {
        return;
    }
    uv_timer_start(
        &idle_, [](uv_timer_t *timer) { static_cast<Connection *>(timer->data)->close(); }, idle_ms, 0);
}

void Connection::received(const char *data, std::size_t length) {
    if (close_when_flushed_) {
        return;
    }
    input_.append(data, length);
    if (busy_) {
        if (input_.size() > max_pending_input && reading_) {
            reading_ = false;
            uv_read_stop(reinterpret_cast<uv_stream_t *>(&tcp_));
        }
        return;
    }
    process();
}

void Connection::process() {
    while (!busy_ && !closing_ && !input_.empty()) {
        llhttp_errno_t error = llhttp_execute(&parser_, input_.data(), input_.size());
        if (error == HPE_PAUSED) {
            const char *stop = llhttp_get_error_pos(&parser_);
            input_.erase(0, static_cast<std::size_t>(stop - input_.data()));
            llhttp_resume(&parser_);
            dispatch();
            continue;
        }
        if (error != HPE_OK) {
            keep_alive_ = false;
            busy_ = true;
            if (too_large_) {
                reply_json(413, R"({"error":{"message":"request body too large","type":"invalid_request_error"}})");
            } else {
                reply_json(400, R"({"error":{"message":"malformed HTTP request","type":"invalid_request_error"}})");
            }
            return;
        }
        input_.clear();
    }
    if (!busy_ && !reading_ && !closing_) {
        start_reading();
    }
}

int Connection::on_url(llhttp_t *parser, const char *at, std::size_t length) {
    Connection *self = owner(parser);
    self->request_.path.append(at, length);
    return self->request_.path.size() > max_head ? -1 : 0;
}

int Connection::on_header_field(llhttp_t *parser, const char *at, std::size_t length) {
    Connection *self = owner(parser);
    if (self->in_value_) {
        self->field_.clear();
        self->value_.clear();
        self->in_value_ = false;
    }
    self->field_.append(at, length);
    return self->field_.size() > max_head ? -1 : 0;
}

int Connection::on_header_value(llhttp_t *parser, const char *at, std::size_t length) {
    Connection *self = owner(parser);
    self->in_value_ = true;
    self->value_.append(at, length);
    return self->value_.size() > max_head ? -1 : 0;
}

int Connection::on_header_value_complete(llhttp_t *parser) {
    Connection *self = owner(parser);
    Header header;
    header.name = std::move(self->field_);
    for (char &c : header.name) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    header.value = std::move(self->value_);
    self->field_.clear();
    self->value_.clear();
    self->in_value_ = false;
    if (self->request_.headers.size() >= 128) {
        return -1;
    }
    self->request_.headers.push_back(std::move(header));
    return 0;
}

int Connection::on_body(llhttp_t *parser, const char *at, std::size_t length) {
    Connection *self = owner(parser);
    if (self->request_.body.size() + length > max_body) {
        self->too_large_ = true;
        return -1;
    }
    self->request_.body.append(at, length);
    return 0;
}

int Connection::on_message_complete(llhttp_t *parser) {
    Connection *self = owner(parser);
    self->keep_alive_ = llhttp_should_keep_alive(parser) != 0;
    self->http10_ = parser->http_major == 1 && parser->http_minor == 0;
    self->request_.method = llhttp_method_name(static_cast<llhttp_method_t>(parser->method));
    return HPE_PAUSED;
}

void Connection::dispatch() {
    busy_ = true;
    streaming_ = false;
    uv_timer_stop(&idle_);
    Request request = std::move(request_);
    request_ = Request();
    field_.clear();
    value_.clear();
    in_value_ = false;
    std::size_t mark = request.path.find('?');
    if (mark != std::string::npos) {
        request.query = request.path.substr(mark + 1);
        request.path.resize(mark);
    }
    request.received_at = now_ms();
    server_.handler_(*this, request);
}

std::size_t Connection::queued() const {
    return output_.size() + writing_;
}

bool Connection::congested() const {
    return closing_ || queued() > high_watermark;
}

void Connection::reply(int status, std::string_view content_type, std::string_view body) {
    if (!busy_ || closing_) {
        return;
    }
    std::string head;
    head.reserve(160);
    head += "HTTP/1.1 " + std::to_string(status) + " " + reason(status) + "\r\nContent-Type: ";
    head += content_type;
    head += "\r\nContent-Length: " + std::to_string(body.size()) + "\r\n";
    head += server_.alt_svc_;
    head += !keep_alive_ ? "Connection: close\r\n\r\n" : http10_ ? "Connection: keep-alive\r\n\r\n" : "\r\n";
    queue(head);
    queue(body);
    finish();
}

void Connection::open_stream(int status, std::string_view content_type) {
    if (!busy_ || closing_ || streaming_) {
        return;
    }
    // HTTP/1.0 has no chunked encoding; the stream ends when the connection does.
    keep_alive_ = keep_alive_ && !http10_;
    streaming_ = true;
    std::string head = "HTTP/1.1 " + std::to_string(status) + " " + reason(status) + "\r\nContent-Type: ";
    head += content_type;
    head += http10_ ? "\r\nCache-Control: no-cache\r\n"
                    : "\r\nTransfer-Encoding: chunked\r\nCache-Control: no-cache\r\nX-Accel-Buffering: no\r\n";
    head += server_.alt_svc_;
    head += keep_alive_ ? "\r\n" : "Connection: close\r\n\r\n";
    queue(head);
}

void Connection::send(std::string_view data) {
    if (!streaming_ || closing_ || data.empty()) {
        return;
    }
    if (http10_) {
        queue(data);
        return;
    }
    char size[20];
    int written = std::snprintf(size, sizeof(size), "%zx\r\n", data.size());
    queue(std::string_view(size, static_cast<std::size_t>(written)));
    queue(data);
    queue("\r\n");
}

void Connection::close_stream() {
    if (!streaming_) {
        return;
    }
    if (!http10_) {
        queue("0\r\n\r\n");
    }
    finish();
}

void Connection::finish() {
    busy_ = false;
    streaming_ = false;
    waiting_drain_ = false;
    if (session_) {
        std::shared_ptr<Session> retired(std::move(session_));
        server_.defer([retired] {});
    }
    if (!keep_alive_) {
        close_when_flushed_ = true;
        return;
    }
    arm_idle();
    std::weak_ptr<Connection> weak = weak_from_this();
    server_.defer([weak] {
        if (auto self = weak.lock()) {
            self->process();
        }
    });
}

void Connection::queue(std::string_view data) {
    if (closing_ || data.empty()) {
        return;
    }
    output_.append(data);
    if (!flush_queued_) {
        flush_queued_ = true;
        server_.flushes_.push_back(weak_from_this());
        uv_idle_start(&server_.idle_, [](uv_idle_t *) {});
    }
}

void Connection::flush() {
    flush_queued_ = false;
    if (closing_) {
        return;
    }
    auto *stream = reinterpret_cast<uv_stream_t *>(&tcp_);
    if (!output_.empty() && writing_ == 0) {
        uv_buf_t buf = uv_buf_init(output_.data(), static_cast<unsigned>(output_.size()));
        int sent = uv_try_write(stream, &buf, 1);
        if (sent > 0) {
            output_.erase(0, static_cast<std::size_t>(sent));
        } else if (sent != UV_EAGAIN && sent != UV_ENOSYS) {
            close();
            return;
        }
    }
    if (!output_.empty()) {
        auto *request = new WriteRequest();
        request->data.swap(output_);
        request->connection = weak_from_this();
        request->request.data = request;
        writing_ += request->data.size();
        uv_buf_t buf = uv_buf_init(request->data.data(), static_cast<unsigned>(request->data.size()));
        int error = uv_write(&request->request, stream, &buf, 1, [](uv_write_t *req, int status) {
            auto *request = static_cast<WriteRequest *>(req->data);
            std::size_t size = request->data.size();
            std::shared_ptr<Connection> connection = request->connection.lock();
            delete request;
            if (connection) {
                connection->writing_ -= size;
                connection->written(status);
            }
        });
        if (error) {
            writing_ -= request->data.size();
            delete request;
            close();
            return;
        }
    }
    written(0);
}

void Connection::written(int status) {
    if (status < 0) {
        close();
        return;
    }
    if (closing_) {
        return;
    }
    if (queued() == 0 && close_when_flushed_) {
        close();
        return;
    }
    if (waiting_drain_ && queued() < low_watermark) {
        waiting_drain_ = false;
        if (session_) {
            session_->on_drain();
        }
    }
}

void Connection::close() {
    if (closing_) {
        return;
    }
    closing_ = true;
    server_.connections_.erase(this);
    auto closed = [](uv_handle_t *handle) {
        auto *self = static_cast<Connection *>(handle->data);
        if (--self->open_handles_ > 0) {
            return;
        }
        if (self->session_) {
            self->session_->on_abort();
            self->session_.reset();
        }
        std::shared_ptr<Connection> keep = std::move(self->self_);
    };
    uv_timer_stop(&idle_);
    uv_close(reinterpret_cast<uv_handle_t *>(&idle_), closed);
    uv_close(reinterpret_cast<uv_handle_t *>(&tcp_), closed);
}

Server::Server(uv_loop_t *loop, Handler handler, std::string alt_svc)
    : loop_(loop), handler_(std::move(handler)), alt_svc_(alt_svc.empty() ? "" : "Alt-Svc: " + alt_svc + "\r\n") {
    uv_check_init(loop_, &check_);
    check_.data = this;
    uv_check_start(&check_, &Server::on_check);
    uv_idle_init(loop_, &idle_);
    idle_.data = this;
}

Server::~Server() {
    close();
}

void Server::accept(uv_stream_t *listener) {
    auto connection = std::make_shared<Connection>(*this);
    uv_tcp_init(loop_, &connection->tcp_);
    connection->tcp_.data = connection.get();
    if (uv_accept(listener, reinterpret_cast<uv_stream_t *>(&connection->tcp_)) != 0) {
        connection->self_ = connection;
        uv_close(reinterpret_cast<uv_handle_t *>(&connection->tcp_),
                 [](uv_handle_t *handle) {
                     auto *self = static_cast<Connection *>(handle->data);
                     std::shared_ptr<Connection> keep = std::move(self->self_);
                 });
        return;
    }
    connection->start();
}

void Server::defer(std::function<void()> task) {
    tasks_.push_back(std::move(task));
    uv_idle_start(&idle_, [](uv_idle_t *) {});
}

void Server::on_check(uv_check_t *handle) {
    auto *server = static_cast<Server *>(handle->data);
    for (int round = 0; round < 8 && (!server->tasks_.empty() || !server->flushes_.empty()); ++round) {
        std::vector<std::function<void()>> tasks;
        tasks.swap(server->tasks_);
        for (auto &task : tasks) {
            task();
        }
        std::vector<std::weak_ptr<Connection>> flushes;
        flushes.swap(server->flushes_);
        for (auto &weak : flushes) {
            if (auto connection = weak.lock()) {
                connection->flush();
            }
        }
    }
    if (server->tasks_.empty() && server->flushes_.empty()) {
        uv_idle_stop(&server->idle_);
    } else {
        uv_idle_start(&server->idle_, [](uv_idle_t *) {});
    }
}

void Server::close() {
    if (closed_) {
        return;
    }
    std::vector<Connection *> open(connections_.begin(), connections_.end());
    for (Connection *connection : open) {
        connection->close();
    }
    closed_ = true;
    uv_check_stop(&check_);
    uv_idle_stop(&idle_);
    uv_close(reinterpret_cast<uv_handle_t *>(&check_), nullptr);
    uv_close(reinterpret_cast<uv_handle_t *>(&idle_), nullptr);
}

}  // namespace gateway
