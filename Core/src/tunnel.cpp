#include "harmony/tunnel.h"

#include <chrono>
#include <cstdlib>
#include <iostream>
#include <thread>

#include "harmony/cancel.h"
#include "harmony/encoding.h"
#include "harmony/ws_client.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {
namespace {

using nlohmann::json;

// A command can build a project; give it room before giving up on it.
constexpr auto tool_timeout = std::chrono::minutes(30);

thread_local std::string routed_device_id;
thread_local std::string routed_folder_path;

std::string environment(const char *name) {
    const char *value = std::getenv(name);
    return value ? value : "";
}

bool machine_tool(const std::string &name) {
    return name == "command" || name == "background_command" || name == "check_command" ||
           name == "wait_background" || name == "list_skills";
}

}  // namespace

TunnelConfig tunnel_config_from_environment() {
    TunnelConfig config;
    config.relay_url = environment("HARMONY_RELAY_URL");
    config.public_url = environment("HARMONY_RELAY_PUBLIC_URL");
    config.secret = environment("HARMONY_RELAY_SECRET");
    if (config.public_url.empty()) {
        config.public_url = config.relay_url;
    }
    return config;
}

std::string tunnel_device_key(const std::string &secret, const std::string &device) {
    return hmac_sha1_hex(secret, "device:" + device);
}

Tunnel &Tunnel::shared() {
    static Tunnel tunnel;
    return tunnel;
}

void Tunnel::start(TunnelConfig config) {
    config_ = std::move(config);
    if (!enabled()) {
        return;
    }
    std::thread([this] { loop(); }).detach();
}

bool Tunnel::enabled() const {
    return !config_.relay_url.empty() && !config_.secret.empty();
}

bool Tunnel::online(const std::string &device) const {
    std::lock_guard<std::mutex> lock(mutex_);
    return online_.count(device) > 0;
}

void Tunnel::on_change(std::function<void()> listener) {
    std::lock_guard<std::mutex> lock(mutex_);
    listener_ = std::move(listener);
}

void Tunnel::changed() {
    std::function<void()> listener;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        listener = listener_;
    }
    if (listener) {
        listener();
    }
}

void Tunnel::loop() {
    int delay = 1;
    while (true) {
        std::string error;
        std::shared_ptr<WebSocketClient> relay = WebSocketClient::connect(
            config_.relay_url + "/relay?role=core&secret=" + config_.secret, error);
        if (!relay) {
            std::cerr << "harmony-tunnel: " << error << "\n";
            std::this_thread::sleep_for(std::chrono::seconds(delay));
            delay = std::min(delay * 2, 30);
            continue;
        }
        delay = 1;
        std::cerr << "harmony-tunnel: connected to the relay\n";
        {
            std::lock_guard<std::mutex> lock(mutex_);
            relay_ = relay;
        }
        std::thread([relay] {
            while (relay->ping()) {
                std::this_thread::sleep_for(std::chrono::seconds(20));
                if (relay->idle_seconds() > 60) {
                    relay->close();
                }
            }
        }).detach();
        while (std::optional<std::string> text = relay->receive()) {
            receive(*text);
        }
        std::cerr << "harmony-tunnel: lost the relay\n";
        {
            std::lock_guard<std::mutex> lock(mutex_);
            relay_.reset();
            online_.clear();
            for (auto &entry : pending_) {
                entry.second.done = true;
                entry.second.output = "The connection to the relay dropped before the computer answered.";
            }
            settled_.notify_all();
        }
        changed();
    }
}

void Tunnel::receive(const std::string &text) {
    json message = json::parse(text, nullptr, false);
    if (!message.is_object()) {
        return;
    }
    std::string type = message.value("type", "");
    if (type == "presence") {
        std::string device = message.value("device", "");
        if (message.value("online", false)) {
            std::lock_guard<std::mutex> lock(mutex_);
            online_.insert(device);
        } else {
            fail_device(device, "The computer went offline before it answered.");
        }
        changed();
    } else if (type == "result") {
        settle(message.value("id", ""), message.value("output", ""));
    } else if (type == "undeliverable") {
        settle(message.value("id", ""), "The computer is offline.");
    }
}

void Tunnel::settle(const std::string &id, const std::string &output) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = pending_.find(id);
    if (found == pending_.end()) {
        return;
    }
    found->second.done = true;
    found->second.output = output;
    settled_.notify_all();
}

void Tunnel::fail_device(const std::string &device, const std::string &output) {
    std::lock_guard<std::mutex> lock(mutex_);
    online_.erase(device);
    for (auto &entry : pending_) {
        if (entry.second.device == device && !entry.second.done) {
            entry.second.done = true;
            entry.second.output = output;
        }
    }
    settled_.notify_all();
}

std::string Tunnel::run(const std::string &device, const std::string &name, const std::string &input,
                        const std::string &folder) {
    if (!enabled()) {
        return "Tunnel mode is not set up on the server.";
    }
    std::unique_lock<std::mutex> lock(mutex_);
    if (!relay_) {
        return "The server cannot reach the relay right now.";
    }
    if (!online_.count(device)) {
        return "The computer is offline. Ask the person to open HarmonyAI on it.";
    }
    std::string id = std::to_string(++next_id_);
    pending_[id].device = device;
    json message = {{"to", device}, {"type", "tool"}, {"id", id},
                    {"name", name}, {"input", input}, {"cwd", folder}};
    std::shared_ptr<WebSocketClient> relay = relay_;
    lock.unlock();
    bool sent = relay->send_text(message.dump());
    lock.lock();
    if (!sent) {
        pending_.erase(id);
        return "The server lost the relay while sending the tool call.";
    }
    Pending &entry = pending_[id];
    auto deadline = std::chrono::steady_clock::now() + tool_timeout;
    while (!entry.done && std::chrono::steady_clock::now() < deadline) {
        if (turn_cancelled()) {
            pending_.erase(id);
            lock.unlock();
            relay->send_text(json({{"to", device}, {"type", "cancel"}, {"id", id}}).dump());
            return "Stopped by the person before the computer answered.";
        }
        settled_.wait_for(lock, std::chrono::milliseconds(200), [&entry] { return entry.done; });
    }
    std::string output = entry.done ? entry.output : "The computer did not answer in time.";
    pending_.erase(id);
    return output;
}

TunnelRoute::TunnelRoute(std::string device, std::string folder)
    : previous_device_(routed_device_id), previous_folder_(routed_folder_path) {
    routed_device_id = std::move(device);
    routed_folder_path = std::move(folder);
}

TunnelRoute::~TunnelRoute() {
    routed_device_id = previous_device_;
    routed_folder_path = previous_folder_;
}

const std::string &routed_folder() {
    return routed_folder_path;
}

const std::string &routed_device() {
    return routed_device_id;
}

std::optional<std::string> tunneled_tool(const ToolCall &call) {
    if (routed_device_id.empty() || !machine_tool(call.name)) {
        return std::nullopt;
    }
    return Tunnel::shared().run(routed_device_id, call.name, call.input, routed_folder_path);
}

}  // namespace harmony
