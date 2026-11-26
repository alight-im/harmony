#ifndef HARMONY_TUNNEL_H
#define HARMONY_TUNNEL_H

// Tunnel mode: Work turns can run their tools on the person's computer rather
// than here. The core holds one connection to a relay (harmony-relay); each
// enrolled computer holds another, and the relay passes messages between them.
//
// A computer proves itself to the relay with a key derived from the relay's
// secret and the computer's id, so the relay keeps no list of its own.

#include <condition_variable>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <string>

#include "harmony/message.h"

namespace harmony {

class WebSocketClient;

struct TunnelConfig {
    // Where the core reaches the relay, as ws://host:port.
    std::string relay_url;
    // Where computers reach it; the relay URL when unset.
    std::string public_url;
    std::string secret;
};

// Reads HARMONY_RELAY_URL, HARMONY_RELAY_PUBLIC_URL and HARMONY_RELAY_SECRET.
TunnelConfig tunnel_config_from_environment();

// The key a computer shows the relay.
std::string tunnel_device_key(const std::string &secret, const std::string &device);

class Tunnel {
public:
    static Tunnel &shared();

    // Keeps a connection to the relay open from a background thread. Does
    // nothing when the config names no relay.
    void start(TunnelConfig config);
    bool enabled() const;
    const TunnelConfig &config() const { return config_; }
    bool online(const std::string &device) const;
    // Called, from the relay thread, whenever a computer comes or goes.
    void on_change(std::function<void()> listener);

    // Runs one tool on a computer, in `folder` when given, and answers its
    // output, or an explanation when the computer cannot be reached.
    std::string run(const std::string &device, const std::string &name, const std::string &input,
                    const std::string &folder = "");

private:
    struct Pending {
        std::string device;
        bool done = false;
        std::string output;
    };

    void loop();
    void receive(const std::string &text);
    void settle(const std::string &id, const std::string &output);
    void fail_device(const std::string &device, const std::string &output);
    void changed();

    TunnelConfig config_;
    mutable std::mutex mutex_;
    std::condition_variable settled_;
    std::shared_ptr<WebSocketClient> relay_;
    std::set<std::string> online_;
    std::map<std::string, Pending> pending_;
    long long next_id_ = 0;
    std::function<void()> listener_;
};

// While alive, the tools this thread's turn runs on the machine go to
// `device` instead, or stay here when it is empty, and work in `folder` when
// one is given. Sub-agents run on the same thread, so theirs do too.
class TunnelRoute {
public:
    TunnelRoute(std::string device, std::string folder);
    ~TunnelRoute();
    TunnelRoute(const TunnelRoute &) = delete;
    TunnelRoute &operator=(const TunnelRoute &) = delete;

private:
    std::string previous_device_;
    std::string previous_folder_;
};

// The folder this thread's tools work in, or empty, and the computer they run
// on, or empty for this machine.
const std::string &routed_folder();
const std::string &routed_device();

// The tool's output from the routed computer, or nullopt when this thread has
// no route or the tool does not touch the machine.
std::optional<std::string> tunneled_tool(const ToolCall &call);

}  // namespace harmony

#endif
