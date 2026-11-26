// The client side: HTTP/1.1 on one worker's loop, parsed with llhttp. A
// connection serves one request at a time; the answer is either a whole body
// or a chunked stream. Output is buffered and written once per loop turn, so a
// burst of small events costs one syscall.
#ifndef HARMONY_GATEWAY_HTTP_SERVER_H
#define HARMONY_GATEWAY_HTTP_SERVER_H

#include <llhttp.h>
#include <uv.h>

#include <functional>
#include <memory>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

#include "keys.h"

namespace gateway {

struct Request {
    std::string method;
    std::string path;
    std::string query;
    std::vector<Header> headers;
    std::string body;
    std::int64_t received_at = 0;

    std::string_view header(std::string_view name) const;
    std::string query_param(std::string_view name) const;
};

// Work a request leaves running after its handler returns, owned by the
// connection until the answer ends or the client leaves.
class Session {
public:
    virtual ~Session() = default;
    // Output fell below the low watermark after `wait_for_drain`.
    virtual void on_drain() {}
    // The client left before the answer ended. Stop all work; the session is
    // deleted right after.
    virtual void on_abort() {}
};

// Where one request's answer goes, over HTTP/1.1 or HTTP/3.
class Responder {
public:
    virtual ~Responder() = default;
    virtual void reply(int status, std::string_view content_type, std::string_view body) = 0;
    void reply_json(int status, std::string_view body) { reply(status, "application/json", body); }
    virtual void open_stream(int status, std::string_view content_type) = 0;
    virtual void send(std::string_view data) = 0;
    virtual void close_stream() = 0;
    // Whether the client is still there.
    virtual bool open() const = 0;
    // Whether enough output is queued that producers should wait.
    virtual bool congested() const = 0;
    virtual void wait_for_drain() = 0;
    virtual void attach(std::unique_ptr<Session> session) = 0;
    // A handle that expires when the client leaves.
    virtual std::weak_ptr<Responder> handle() = 0;
};

using Handler = std::function<void(Responder &, Request &)>;

// Output above this makes a stream congested; below the low mark it drains.
constexpr std::size_t high_watermark = 4u << 20;
constexpr std::size_t low_watermark = 1u << 20;

class Server;

class Connection : public Responder, public std::enable_shared_from_this<Connection> {
public:
    Connection(Server &server);
    ~Connection() override;

    void reply(int status, std::string_view content_type, std::string_view body) override;
    void open_stream(int status, std::string_view content_type) override;
    void send(std::string_view data) override;
    void close_stream() override;

    bool open() const override { return !closing_; }
    bool congested() const override;
    void wait_for_drain() override { waiting_drain_ = true; }
    void attach(std::unique_ptr<Session> session) override { session_ = std::move(session); }
    std::weak_ptr<Responder> handle() override { return weak_from_this(); }

private:
    friend class Server;
    static int on_url(llhttp_t *parser, const char *at, std::size_t length);
    static int on_header_field(llhttp_t *parser, const char *at, std::size_t length);
    static int on_header_value(llhttp_t *parser, const char *at, std::size_t length);
    static int on_header_value_complete(llhttp_t *parser);
    static int on_body(llhttp_t *parser, const char *at, std::size_t length);
    static int on_message_complete(llhttp_t *parser);
    static const llhttp_settings_t &settings();

    void start();
    void start_reading();
    void received(const char *data, std::size_t length);
    void process();
    void dispatch();
    void finish();
    void queue(std::string_view data);
    void flush();
    void written(int status);
    void close();
    void arm_idle();
    std::size_t queued() const;

    Server &server_;
    uv_tcp_t tcp_;
    uv_timer_t idle_;
    llhttp_t parser_;
    int open_handles_ = 0;
    Request request_;
    std::string field_;
    std::string value_;
    bool in_value_ = false;
    bool too_large_ = false;
    std::string input_;
    std::string output_;
    std::size_t writing_ = 0;
    bool flush_queued_ = false;
    bool busy_ = false;
    bool keep_alive_ = true;
    bool http10_ = false;
    bool streaming_ = false;
    bool closing_ = false;
    bool close_when_flushed_ = false;
    bool waiting_drain_ = false;
    bool reading_ = false;
    std::unique_ptr<Session> session_;
    std::shared_ptr<Connection> self_;
};

class Server {
public:
    // `alt_svc`, when set, is advertised on every answer.
    Server(uv_loop_t *loop, Handler handler, std::string alt_svc = {});
    ~Server();

    // Accepts every pending connection on a listening socket.
    void accept(uv_stream_t *listener);
    // Runs `task` after the current callbacks, on the same loop.
    void defer(std::function<void()> task);
    // Closes every connection, aborting their sessions.
    void close();

private:
    friend class Connection;
    static void on_check(uv_check_t *handle);

    uv_loop_t *loop_;
    Handler handler_;
    std::string alt_svc_;
    uv_check_t check_;
    uv_idle_t idle_;
    bool closed_ = false;
    std::vector<std::function<void()>> tasks_;
    std::vector<std::weak_ptr<Connection>> flushes_;
    std::unordered_set<Connection *> connections_;
};

}  // namespace gateway

#endif
