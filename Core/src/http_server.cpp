#include "harmony/http_server.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <cctype>
#include <cerrno>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <thread>
#include <vector>

#include "harmony/encoding.h"

namespace harmony {
namespace {

constexpr std::size_t header_limit = 64 * 1024;
constexpr std::size_t body_limit = 64 * 1024 * 1024;
constexpr std::size_t frame_limit = 16 * 1024 * 1024;

std::string lower(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return text;
}

std::string trim(const std::string &text) {
    std::size_t start = text.find_first_not_of(" \t");
    std::size_t end = text.find_last_not_of(" \t\r");
    return start == std::string::npos ? "" : text.substr(start, end - start + 1);
}

bool write_all(int fd, const char *data, std::size_t length) {
    while (length > 0) {
        ssize_t count = ::send(fd, data, length, 0);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            return false;
        }
        data += count;
        length -= static_cast<std::size_t>(count);
    }
    return true;
}

// Reads until `buffer` holds at least `want` bytes.
bool fill(int fd, std::string &buffer, std::size_t want) {
    char chunk[16384];
    while (buffer.size() < want) {
        ssize_t count = ::recv(fd, chunk, sizeof(chunk), 0);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            return false;
        }
        buffer.append(chunk, static_cast<std::size_t>(count));
    }
    return true;
}

const char *reason(int status) {
    switch (status) {
    case 200: return "OK";
    case 101: return "Switching Protocols";
    case 400: return "Bad Request";
    case 404: return "Not Found";
    case 405: return "Method Not Allowed";
    case 409: return "Conflict";
    case 411: return "Length Required";
    case 413: return "Payload Too Large";
    case 500: return "Internal Server Error";
    case 503: return "Service Unavailable";
    default: return "Status";
    }
}

void parse_query(const std::string &text, std::map<std::string, std::string> &out) {
    std::size_t start = 0;
    while (start <= text.size()) {
        std::size_t end = text.find('&', start);
        std::string pair = text.substr(start, end == std::string::npos ? std::string::npos : end - start);
        if (!pair.empty()) {
            std::size_t equals = pair.find('=');
            out[url_decode(pair.substr(0, equals))] =
                equals == std::string::npos ? "" : url_decode(pair.substr(equals + 1));
        }
        if (end == std::string::npos) {
            break;
        }
        start = end + 1;
    }
}

// Reads one request off the connection. `buffer` carries bytes past it over to
// the next call.
bool read_request(int fd, std::string &buffer, HttpRequest &request, int &error_status) {
    std::size_t header_end;
    while ((header_end = buffer.find("\r\n\r\n")) == std::string::npos) {
        if (buffer.size() > header_limit) {
            error_status = 413;
            return false;
        }
        if (!fill(fd, buffer, buffer.size() + 1)) {
            return false;
        }
    }
    std::string head = buffer.substr(0, header_end);
    buffer.erase(0, header_end + 4);

    std::size_t line_end = head.find("\r\n");
    std::string request_line = head.substr(0, line_end);
    std::size_t first_space = request_line.find(' ');
    std::size_t second_space = request_line.find(' ', first_space + 1);
    if (first_space == std::string::npos || second_space == std::string::npos) {
        error_status = 400;
        return false;
    }
    request.method = request_line.substr(0, first_space);
    std::string target = request_line.substr(first_space + 1, second_space - first_space - 1);
    std::size_t question = target.find('?');
    request.path = url_decode(target.substr(0, question));
    if (question != std::string::npos) {
        parse_query(target.substr(question + 1), request.query);
    }

    std::size_t at = line_end == std::string::npos ? head.size() : line_end + 2;
    while (at < head.size()) {
        std::size_t next = head.find("\r\n", at);
        std::string line = head.substr(at, next == std::string::npos ? std::string::npos : next - at);
        std::size_t colon = line.find(':');
        if (colon != std::string::npos) {
            request.headers[lower(trim(line.substr(0, colon)))] = trim(line.substr(colon + 1));
        }
        if (next == std::string::npos) {
            break;
        }
        at = next + 2;
    }

    if (lower(request.header("transfer-encoding")).find("chunked") != std::string::npos) {
        error_status = 411;
        return false;
    }
    std::size_t length = 0;
    std::string length_text = request.header("content-length");
    if (!length_text.empty()) {
        errno = 0;
        unsigned long long parsed = std::strtoull(length_text.c_str(), nullptr, 10);
        if (errno != 0 || parsed > body_limit) {
            error_status = 413;
            return false;
        }
        length = static_cast<std::size_t>(parsed);
    }
    if (length > buffer.size() && lower(request.header("expect")) == "100-continue") {
        const char continue_line[] = "HTTP/1.1 100 Continue\r\n\r\n";
        if (!write_all(fd, continue_line, sizeof(continue_line) - 1)) {
            return false;
        }
    }
    if (!fill(fd, buffer, length)) {
        return false;
    }
    request.body = buffer.substr(0, length);
    buffer.erase(0, length);
    return true;
}

bool write_response(int fd, const HttpResponse &response, bool keep_alive);

bool write_file_response(int fd, const HttpResponse &response, bool keep_alive) {
    std::ifstream in(response.file_path, std::ios::binary);
    std::error_code error;
    std::uintmax_t size = std::filesystem::file_size(response.file_path, error);
    if (!in || error) {
        HttpResponse missing;
        missing.status = 404;
        missing.body = R"({"ok":false,"error":{"code":"not_found","message":"Not found."}})";
        return write_response(fd, missing, keep_alive);
    }
    std::string head = "HTTP/1.1 200 OK\r\nContent-Type: " + response.content_type +
                       "\r\nContent-Length: " + std::to_string(size) +
                       "\r\nContent-Disposition: attachment; filename=\"" + response.download + "\"" +
                       "\r\nCache-Control: no-store" +
                       (keep_alive ? "\r\nConnection: keep-alive" : "\r\nConnection: close") + "\r\n\r\n";
    if (!write_all(fd, head.data(), head.size())) {
        return false;
    }
    std::vector<char> chunk(1 << 20);
    while (in) {
        in.read(chunk.data(), static_cast<std::streamsize>(chunk.size()));
        if (in.gcount() > 0 && !write_all(fd, chunk.data(), static_cast<std::size_t>(in.gcount()))) {
            return false;
        }
    }
    return true;
}

bool write_response(int fd, const HttpResponse &response, bool keep_alive) {
    if (!response.file_path.empty()) {
        return write_file_response(fd, response, keep_alive);
    }
    std::string head = "HTTP/1.1 " + std::to_string(response.status) + " " + reason(response.status) +
                       "\r\nContent-Type: " + response.content_type +
                       "\r\nContent-Length: " + std::to_string(response.body.size()) +
                       "\r\nCache-Control: no-store" +
                       (keep_alive ? "\r\nConnection: keep-alive" : "\r\nConnection: close") +
                       "\r\n\r\n";
    return write_all(fd, head.data(), head.size()) &&
           write_all(fd, response.body.data(), response.body.size());
}

void set_timeout(int fd, int seconds) {
    timeval timeout{seconds, 0};
    ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
}

int bind_listener(int family, const std::string &address, int port, std::string &error) {
    int fd = ::socket(family, SOCK_STREAM, 0);
    if (fd < 0) {
        error = std::strerror(errno);
        return -1;
    }
    int one = 1;
    ::setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    int bound;
    if (family == AF_INET6) {
        ::setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &one, sizeof(one));
        sockaddr_in6 addr{};
        addr.sin6_family = AF_INET6;
        addr.sin6_port = htons(static_cast<std::uint16_t>(port));
        ::inet_pton(AF_INET6, address.c_str(), &addr.sin6_addr);
        bound = ::bind(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr));
    } else {
        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_port = htons(static_cast<std::uint16_t>(port));
        ::inet_pton(AF_INET, address.c_str(), &addr.sin_addr);
        bound = ::bind(fd, reinterpret_cast<sockaddr *>(&addr), sizeof(addr));
    }
    if (bound != 0 || ::listen(fd, 64) != 0) {
        error = address + ":" + std::to_string(port) + ": " + std::strerror(errno);
        ::close(fd);
        return -1;
    }
    return fd;
}

}  // namespace

std::string HttpRequest::header(const std::string &name) const {
    auto found = headers.find(name);
    return found == headers.end() ? "" : found->second;
}

std::string HttpRequest::param(const std::string &name) const {
    auto found = query.find(name);
    return found == query.end() ? "" : found->second;
}

bool WebSocketPeer::send_frame(int opcode, const std::string &payload) {
    if (!open_) {
        return false;
    }
    std::string frame;
    frame += static_cast<char>(0x80 | opcode);
    std::size_t length = payload.size();
    if (length < 126) {
        frame += static_cast<char>(length);
    } else if (length < 65536) {
        frame += static_cast<char>(126);
        frame += static_cast<char>((length >> 8) & 0xFF);
        frame += static_cast<char>(length & 0xFF);
    } else {
        frame += static_cast<char>(127);
        for (int shift = 56; shift >= 0; shift -= 8) {
            frame += static_cast<char>((static_cast<std::uint64_t>(length) >> shift) & 0xFF);
        }
    }
    frame += payload;
    std::lock_guard<std::mutex> lock(write_mutex_);
    if (!write_all(fd_, frame.data(), frame.size())) {
        open_ = false;
        ::shutdown(fd_, SHUT_RDWR);
        return false;
    }
    return true;
}

WebSocketPeer::~WebSocketPeer() {
    ::close(fd_);
}

bool WebSocketPeer::send_text(const std::string &text) {
    return send_frame(1, text);
}

void WebSocketPeer::close() {
    if (open_.exchange(false)) {
        ::shutdown(fd_, SHUT_RDWR);
    }
}

bool HttpServer::listen(const std::string &host, int port, std::string &error) {
    std::vector<std::pair<int, std::string>> addresses;
    if (host == "localhost") {
        addresses = {{AF_INET, "127.0.0.1"}, {AF_INET6, "::1"}};
    } else if (host.find(':') != std::string::npos) {
        addresses = {{AF_INET6, host}};
    } else {
        addresses = {{AF_INET, host}};
    }
    for (const auto &[family, address] : addresses) {
        std::string reason_text;
        int fd = bind_listener(family, address, port, reason_text);
        if (fd >= 0) {
            listeners_.push_back(fd);
        } else if (family == AF_INET || addresses.size() == 1) {
            error = reason_text;
            return false;
        }
    }
    return !listeners_.empty();
}

void HttpServer::run() {
    std::vector<std::thread> loops;
    for (std::size_t index = 1; index < listeners_.size(); ++index) {
        loops.emplace_back([this, index] { accept_loop(listeners_[index]); });
    }
    if (!listeners_.empty()) {
        accept_loop(listeners_[0]);
    }
    for (std::thread &loop : loops) {
        loop.join();
    }
}

void HttpServer::accept_loop(int listener) {
    while (true) {
        int fd = ::accept(listener, nullptr, nullptr);
        if (fd < 0) {
            if (errno == EINTR || errno == ECONNABORTED || errno == EMFILE) {
                continue;
            }
            std::cerr << "harmony-http: accept failed: " << std::strerror(errno) << "\n";
            return;
        }
        int one = 1;
        ::setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
#ifdef SO_NOSIGPIPE
        ::setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
        std::thread([this, fd] { serve_connection(fd); }).detach();
    }
}

void HttpServer::serve_connection(int fd) {
    set_timeout(fd, 120);
    std::string buffer;
    while (true) {
        HttpRequest request;
        int error_status = 0;
        if (!read_request(fd, buffer, request, error_status)) {
            if (error_status != 0) {
                HttpResponse response;
                response.status = error_status;
                response.body = R"({"ok":false,"error":{"code":"bad_request","message":"bad request"}})";
                write_response(fd, response, false);
            }
            break;
        }
        if (gate_) {
            if (std::optional<HttpResponse> refused = gate_(request)) {
                write_response(fd, *refused, false);
                break;
            }
        }
        if (request.path == socket_path_ && lower(request.header("upgrade")) == "websocket") {
            std::string accept_key = request.header("sec-websocket-key") +
                                     "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
            std::array<std::uint8_t, 20> digest = sha1(accept_key);
            std::string head = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n"
                               "Connection: Upgrade\r\nSec-WebSocket-Accept: " +
                               base64_encode(std::string(digest.begin(), digest.end())) + "\r\n\r\n";
            if (write_all(fd, head.data(), head.size())) {
                // The peer owns the socket from here, and closes it when the
                // last holder lets go.
                serve_socket(fd, request);
                return;
            }
            break;
        }
        HttpResponse response = handler_(request);
        bool keep_alive = lower(request.header("connection")) != "close";
        if (!write_response(fd, response, keep_alive) || !keep_alive) {
            break;
        }
    }
    ::close(fd);
}

void HttpServer::serve_socket(int fd, const HttpRequest &request) {
    // The client pings every few seconds; a minute of silence is a dead peer.
    set_timeout(fd, 60);
    auto peer = std::make_shared<WebSocketPeer>(fd);
    peer->host = request.header("host");
    peer->query = request.query;
    peer->user = request.user;
    if (sockets_.opened) {
        sockets_.opened(peer);
    }
    std::string buffer;
    std::string message;
    while (peer->open()) {
        if (!fill(fd, buffer, 2)) {
            break;
        }
        std::uint8_t first = static_cast<std::uint8_t>(buffer[0]);
        std::uint8_t second = static_cast<std::uint8_t>(buffer[1]);
        int opcode = first & 0x0F;
        bool final_frame = (first & 0x80) != 0;
        bool masked = (second & 0x80) != 0;
        std::uint64_t length = second & 0x7F;
        std::size_t header = 2;
        if (length == 126) {
            if (!fill(fd, buffer, 4)) {
                break;
            }
            length = (static_cast<std::uint8_t>(buffer[2]) << 8) | static_cast<std::uint8_t>(buffer[3]);
            header = 4;
        } else if (length == 127) {
            if (!fill(fd, buffer, 10)) {
                break;
            }
            length = 0;
            for (int index = 2; index < 10; ++index) {
                length = (length << 8) | static_cast<std::uint8_t>(buffer[static_cast<std::size_t>(index)]);
            }
            header = 10;
        }
        if (length > frame_limit || message.size() + length > frame_limit) {
            break;
        }
        std::size_t mask_at = header;
        if (masked) {
            header += 4;
        }
        std::size_t total = header + static_cast<std::size_t>(length);
        if (!fill(fd, buffer, total)) {
            break;
        }
        std::string payload = buffer.substr(header, static_cast<std::size_t>(length));
        if (masked) {
            for (std::size_t index = 0; index < payload.size(); ++index) {
                payload[index] = static_cast<char>(payload[index] ^ buffer[mask_at + index % 4]);
            }
        }
        buffer.erase(0, total);

        if (opcode == 8) {
            peer->send_frame(8, payload.substr(0, 2));
            break;
        }
        if (opcode == 9) {
            peer->send_frame(10, payload);
            continue;
        }
        if (opcode == 10) {
            continue;
        }
        message += payload;
        if (final_frame) {
            if (sockets_.message) {
                sockets_.message(peer, message);
            }
            message.clear();
        }
    }
    peer->close();
    if (sockets_.closed) {
        sockets_.closed(peer);
    }
}

}  // namespace harmony
