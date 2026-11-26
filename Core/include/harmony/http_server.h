#ifndef HARMONY_HTTP_SERVER_H
#define HARMONY_HTTP_SERVER_H

// A small HTTP/1.1 server with WebSocket upgrade, over plain sockets. Each
// connection gets its own thread; requests on it are served in order and the
// connection is kept alive between them.

#include <atomic>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace harmony {

struct HttpRequest {
    std::string method;
    std::string path;
    std::map<std::string, std::string> query;
    // Header names are lower-cased.
    std::map<std::string, std::string> headers;
    std::string body;
    // Who sent it, as the gate found; empty when nobody signed in.
    std::string user;

    std::string header(const std::string &name) const;
    std::string param(const std::string &name) const;
};

struct HttpResponse {
    int status = 200;
    std::string content_type = "application/json";
    std::string body;
    // When set, the body is this file, sent as a download named `download`.
    std::string file_path;
    std::string download;
};

// One open WebSocket. Safe to send on from any thread.
class WebSocketPeer {
public:
    explicit WebSocketPeer(int fd) : fd_(fd) {}
    ~WebSocketPeer();
    WebSocketPeer(const WebSocketPeer &) = delete;
    WebSocketPeer &operator=(const WebSocketPeer &) = delete;
    bool send_text(const std::string &text);
    bool open() const { return open_; }
    bool send_frame(int opcode, const std::string &payload);
    void close();

    // The Host header and query the connection was opened with.
    std::string host;
    std::map<std::string, std::string> query;
    // Who opened it, as the gate found.
    std::string user;

private:
    int fd_;
    std::mutex write_mutex_;
    std::atomic<bool> open_{true};
};

struct WebSocketHandlers {
    std::function<void(const std::shared_ptr<WebSocketPeer> &)> opened;
    std::function<void(const std::shared_ptr<WebSocketPeer> &, const std::string &)> message;
    std::function<void(const std::shared_ptr<WebSocketPeer> &)> closed;
};

class HttpServer {
public:
    using Handler = std::function<HttpResponse(const HttpRequest &)>;
    // Runs before every request and WebSocket upgrade; a response refuses it.
    // It may fill in `user`.
    using Gate = std::function<std::optional<HttpResponse>(HttpRequest &)>;

    HttpServer(Handler handler, WebSocketHandlers sockets, std::string socket_path)
        : handler_(std::move(handler)), sockets_(std::move(sockets)),
          socket_path_(std::move(socket_path)) {}

    void set_gate(Gate gate) { gate_ = std::move(gate); }

    // Binds `host:port`. "localhost" binds both 127.0.0.1 and ::1.
    bool listen(const std::string &host, int port, std::string &error);

    // Accepts connections until the process ends. Blocks.
    void run();

private:
    void accept_loop(int listener);
    void serve_connection(int fd);
    void serve_socket(int fd, const HttpRequest &request);

    Handler handler_;
    Gate gate_;
    WebSocketHandlers sockets_;
    std::string socket_path_;
    std::vector<int> listeners_;
};

}  // namespace harmony

#endif
