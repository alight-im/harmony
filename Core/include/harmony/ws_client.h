#ifndef HARMONY_WS_CLIENT_H
#define HARMONY_WS_CLIENT_H

// A WebSocket client over plain TCP, for the core's connection to the relay.
// Only ws:// URLs: the relay is reached on a private network or through a
// proxy that terminates TLS.

#include <atomic>
#include <memory>
#include <mutex>
#include <optional>
#include <string>

namespace harmony {

class WebSocketClient {
public:
    // Connects and completes the handshake. Null with `error` set on failure.
    static std::unique_ptr<WebSocketClient> connect(const std::string &url, std::string &error);
    ~WebSocketClient();
    WebSocketClient(const WebSocketClient &) = delete;
    WebSocketClient &operator=(const WebSocketClient &) = delete;

    // Safe to call from any thread.
    bool send_text(const std::string &text);
    bool ping();
    // The next text message, answering pings on the way. Nullopt once closed.
    std::optional<std::string> receive();
    void close();
    // Seconds since anything arrived from the peer.
    long long idle_seconds() const;

private:
    explicit WebSocketClient(int fd) : fd_(fd) {}
    bool send_frame(int opcode, const std::string &payload);
    bool fill(std::size_t want);

    int fd_;
    std::mutex write_mutex_;
    std::atomic<bool> open_{true};
    std::atomic<long long> last_heard_{0};
    std::string buffer_;
};

}  // namespace harmony

#endif
