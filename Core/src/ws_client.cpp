#include "harmony/ws_client.h"

#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <cstring>
#include <random>

#include "harmony/encoding.h"

namespace harmony {
namespace {

constexpr std::size_t frame_limit = 64 * 1024 * 1024;

long long now_seconds() {
    using namespace std::chrono;
    return duration_cast<seconds>(steady_clock::now().time_since_epoch()).count();
}

struct Target {
    std::string host;
    std::string port = "80";
    std::string path = "/";
};

std::optional<Target> parse_url(const std::string &url) {
    const std::string scheme = "ws://";
    if (url.rfind(scheme, 0) != 0) {
        return std::nullopt;
    }
    Target target;
    std::string rest = url.substr(scheme.size());
    std::size_t slash = rest.find('/');
    std::string authority = rest.substr(0, slash);
    if (slash != std::string::npos) {
        target.path = rest.substr(slash);
    }
    std::size_t colon = authority.rfind(':');
    if (colon != std::string::npos && authority.find(']', colon) == std::string::npos) {
        target.port = authority.substr(colon + 1);
        authority = authority.substr(0, colon);
    }
    if (authority.size() > 2 && authority.front() == '[' && authority.back() == ']') {
        authority = authority.substr(1, authority.size() - 2);
    }
    target.host = authority;
    return target.host.empty() ? std::nullopt : std::optional<Target>(target);
}

int open_socket(const Target &target, std::string &error) {
    addrinfo hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    addrinfo *found = nullptr;
    if (int status = ::getaddrinfo(target.host.c_str(), target.port.c_str(), &hints, &found)) {
        error = std::string("cannot resolve ") + target.host + ": " + ::gai_strerror(status);
        return -1;
    }
    int fd = -1;
    for (addrinfo *entry = found; entry; entry = entry->ai_next) {
        fd = ::socket(entry->ai_family, entry->ai_socktype, entry->ai_protocol);
        if (fd < 0) {
            continue;
        }
        if (::connect(fd, entry->ai_addr, entry->ai_addrlen) == 0) {
            break;
        }
        ::close(fd);
        fd = -1;
    }
    ::freeaddrinfo(found);
    if (fd < 0) {
        error = "cannot connect to " + target.host + ":" + target.port;
        return -1;
    }
    int one = 1;
    ::setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
#ifdef SO_NOSIGPIPE
    ::setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
    return fd;
}

bool write_all(int fd, const std::string &data) {
    std::size_t sent = 0;
    while (sent < data.size()) {
        ssize_t wrote = ::send(fd, data.data() + sent, data.size() - sent, 0);
        if (wrote <= 0) {
            if (wrote < 0 && errno == EINTR) {
                continue;
            }
            return false;
        }
        sent += static_cast<std::size_t>(wrote);
    }
    return true;
}

}  // namespace

std::unique_ptr<WebSocketClient> WebSocketClient::connect(const std::string &url, std::string &error) {
    std::optional<Target> target = parse_url(url);
    if (!target) {
        error = "not a ws:// URL: " + url;
        return nullptr;
    }
    int fd = open_socket(*target, error);
    if (fd < 0) {
        return nullptr;
    }
    std::unique_ptr<WebSocketClient> client(new WebSocketClient(fd));
    std::string key = base64_encode(random_hex(8));
    std::string request = "GET " + target->path + " HTTP/1.1\r\nHost: " + target->host + ":" +
                          target->port +
                          "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: " + key +
                          "\r\nSec-WebSocket-Version: 13\r\n\r\n";
    if (!write_all(fd, request)) {
        error = "the relay closed the connection";
        return nullptr;
    }
    std::size_t end = std::string::npos;
    while ((end = client->buffer_.find("\r\n\r\n")) == std::string::npos) {
        if (client->buffer_.size() > 16384 || !client->fill(client->buffer_.size() + 1)) {
            error = "the relay did not answer the handshake";
            return nullptr;
        }
    }
    std::string head = client->buffer_.substr(0, end);
    client->buffer_.erase(0, end + 4);
    if (head.rfind("HTTP/1.1 101", 0) != 0) {
        error = "the relay refused the connection: " + head.substr(0, head.find("\r\n"));
        return nullptr;
    }
    client->last_heard_ = now_seconds();
    return client;
}

WebSocketClient::~WebSocketClient() {
    close();
    ::close(fd_);
}

void WebSocketClient::close() {
    if (open_.exchange(false)) {
        ::shutdown(fd_, SHUT_RDWR);
    }
}

long long WebSocketClient::idle_seconds() const {
    return now_seconds() - last_heard_;
}

bool WebSocketClient::send_text(const std::string &text) {
    return send_frame(1, text);
}

bool WebSocketClient::ping() {
    return send_frame(9, "");
}

bool WebSocketClient::send_frame(int opcode, const std::string &payload) {
    std::string frame;
    frame += static_cast<char>(0x80 | opcode);
    std::size_t length = payload.size();
    if (length < 126) {
        frame += static_cast<char>(0x80 | length);
    } else if (length <= 0xFFFF) {
        frame += static_cast<char>(0x80 | 126);
        frame += static_cast<char>((length >> 8) & 0xFF);
        frame += static_cast<char>(length & 0xFF);
    } else {
        frame += static_cast<char>(0x80 | 127);
        for (int shift = 56; shift >= 0; shift -= 8) {
            frame += static_cast<char>((static_cast<std::uint64_t>(length) >> shift) & 0xFF);
        }
    }
    static thread_local std::mt19937 engine{std::random_device{}()};
    char mask[4];
    for (char &byte : mask) {
        byte = static_cast<char>(engine() & 0xFF);
    }
    frame.append(mask, 4);
    for (std::size_t index = 0; index < length; ++index) {
        frame += static_cast<char>(payload[index] ^ mask[index % 4]);
    }
    std::lock_guard<std::mutex> lock(write_mutex_);
    if (!open_) {
        return false;
    }
    if (!write_all(fd_, frame)) {
        close();
        return false;
    }
    return true;
}

bool WebSocketClient::fill(std::size_t want) {
    char chunk[16384];
    while (buffer_.size() < want) {
        ssize_t got = ::recv(fd_, chunk, sizeof(chunk), 0);
        if (got <= 0) {
            if (got < 0 && errno == EINTR) {
                continue;
            }
            return false;
        }
        buffer_.append(chunk, static_cast<std::size_t>(got));
    }
    return true;
}

std::optional<std::string> WebSocketClient::receive() {
    std::string message;
    while (open_) {
        if (!fill(2)) {
            break;
        }
        int opcode = static_cast<std::uint8_t>(buffer_[0]) & 0x0F;
        bool final_frame = (static_cast<std::uint8_t>(buffer_[0]) & 0x80) != 0;
        std::uint64_t length = static_cast<std::uint8_t>(buffer_[1]) & 0x7F;
        std::size_t header = 2;
        if (length == 126) {
            if (!fill(4)) {
                break;
            }
            length = (static_cast<std::uint8_t>(buffer_[2]) << 8) | static_cast<std::uint8_t>(buffer_[3]);
            header = 4;
        } else if (length == 127) {
            if (!fill(10)) {
                break;
            }
            length = 0;
            for (std::size_t index = 2; index < 10; ++index) {
                length = (length << 8) | static_cast<std::uint8_t>(buffer_[index]);
            }
            header = 10;
        }
        if (length > frame_limit || message.size() + length > frame_limit) {
            break;
        }
        std::size_t total = header + static_cast<std::size_t>(length);
        if (!fill(total)) {
            break;
        }
        std::string payload = buffer_.substr(header, static_cast<std::size_t>(length));
        buffer_.erase(0, total);
        last_heard_ = now_seconds();
        if (opcode == 8) {
            break;
        }
        if (opcode == 9) {
            send_frame(10, payload);
            continue;
        }
        if (opcode == 10) {
            continue;
        }
        message += payload;
        if (final_frame) {
            return message;
        }
    }
    close();
    return std::nullopt;
}

}  // namespace harmony
