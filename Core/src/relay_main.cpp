// harmony-relay: passes Tunnel mode's messages between the core and the
// computers that run Work's tools. Both sides connect out to it, so neither
// needs to be reachable from the other.
//
// The core connects to /relay?role=core&secret=S. A computer connects to
// /relay?role=device&id=D&key=K, where K is the key the core derived from S
// and D when it enrolled the computer. Messages from the core name a computer
// in "to"; messages from a computer reach the core with "from" set.

#include <csignal>
#include <cstdlib>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>

#include "harmony/http_server.h"
#include "harmony/tunnel.h"
#include "third_party/nlohmann/json.hpp"

namespace {

using harmony::WebSocketPeer;
using nlohmann::json;
using Peer = std::shared_ptr<WebSocketPeer>;

std::string environment(const char *name) {
    const char *value = std::getenv(name);
    return value ? value : "";
}

bool same_secret(const std::string &given, const std::string &expected) {
    if (given.size() != expected.size()) {
        return false;
    }
    unsigned char difference = 0;
    for (std::size_t index = 0; index < given.size(); ++index) {
        difference |= static_cast<unsigned char>(given[index] ^ expected[index]);
    }
    return difference == 0;
}

std::string query(const Peer &peer, const std::string &name) {
    auto found = peer->query.find(name);
    return found == peer->query.end() ? "" : found->second;
}

class Relay {
public:
    explicit Relay(std::string secret) : secret_(std::move(secret)) {}

    void opened(const Peer &peer) {
        std::string role = query(peer, "role");
        std::lock_guard<std::mutex> lock(mutex_);
        if (role == "core" && same_secret(query(peer, "secret"), secret_)) {
            if (core_) {
                core_->close();
            }
            core_ = peer;
            for (const auto &entry : devices_) {
                presence(entry.first, true);
            }
            std::cout << "harmony-relay: core connected\n";
            return;
        }
        std::string id = query(peer, "id");
        if (role == "device" && !id.empty() &&
            same_secret(query(peer, "key"), harmony::tunnel_device_key(secret_, id))) {
            auto existing = devices_.find(id);
            if (existing != devices_.end()) {
                existing->second->close();
            }
            devices_[id] = peer;
            names_[peer.get()] = id;
            presence(id, true);
            peer->send_text(R"({"type":"welcome"})");
            std::cout << "harmony-relay: computer " << id << " connected\n";
            return;
        }
        peer->close();
    }

    void message(const Peer &peer, const std::string &text) {
        json message = json::parse(text, nullptr, false);
        if (!message.is_object()) {
            return;
        }
        std::lock_guard<std::mutex> lock(mutex_);
        if (peer == core_) {
            std::string to = message.value("to", "");
            message.erase("to");
            auto device = devices_.find(to);
            if (device == devices_.end() || !device->second->send_text(message.dump())) {
                core_->send_text(json{{"type", "undeliverable"},
                                      {"id", message.value("id", "")},
                                      {"device", to}}
                                     .dump());
            }
            return;
        }
        auto name = names_.find(peer.get());
        if (name == names_.end() || !core_) {
            return;
        }
        message["from"] = name->second;
        core_->send_text(message.dump());
    }

    void closed(const Peer &peer) {
        std::lock_guard<std::mutex> lock(mutex_);
        if (peer == core_) {
            core_.reset();
            std::cout << "harmony-relay: core disconnected\n";
            return;
        }
        auto name = names_.find(peer.get());
        if (name == names_.end()) {
            return;
        }
        std::string id = name->second;
        names_.erase(name);
        auto device = devices_.find(id);
        if (device != devices_.end() && device->second == peer) {
            devices_.erase(device);
            presence(id, false);
            std::cout << "harmony-relay: computer " << id << " disconnected\n";
        }
    }

private:
    void presence(const std::string &device, bool online) {
        if (core_) {
            core_->send_text(json{{"type", "presence"}, {"device", device}, {"online", online}}.dump());
        }
    }

    std::string secret_;
    std::mutex mutex_;
    Peer core_;
    std::map<std::string, Peer> devices_;
    std::map<const WebSocketPeer *, std::string> names_;
};

}  // namespace

int main() {
    std::signal(SIGPIPE, SIG_IGN);
    std::cout << std::unitbuf;
    std::string secret = environment("HARMONY_RELAY_SECRET");
    if (secret.size() < 16) {
        std::cerr << "harmony-relay: set HARMONY_RELAY_SECRET to at least 16 characters\n";
        return 1;
    }
    std::string host = environment("HARMONY_RELAY_HOST");
    std::string port = environment("HARMONY_RELAY_PORT");
    Relay relay(secret);
    harmony::WebSocketHandlers sockets;
    sockets.opened = [&relay](const Peer &peer) { relay.opened(peer); };
    sockets.message = [&relay](const Peer &peer, const std::string &text) { relay.message(peer, text); };
    sockets.closed = [&relay](const Peer &peer) { relay.closed(peer); };
    harmony::HttpServer server(
        [](const harmony::HttpRequest &request) {
            harmony::HttpResponse response;
            if (request.path == "/health") {
                response.body = R"({"ok":true})";
            } else {
                response.status = 404;
                response.body = R"({"ok":false})";
            }
            return response;
        },
        sockets, "/relay");
    std::string error;
    std::string listen_host = host.empty() ? "0.0.0.0" : host;
    int listen_port = port.empty() ? 7430 : std::atoi(port.c_str());
    if (!server.listen(listen_host, listen_port, error)) {
        std::cerr << "harmony-relay: " << error << std::endl;
        return 1;
    }
    std::cout << "harmony-relay: listening on " << listen_host << ":" << listen_port << std::endl;
    server.run();
}
