#include <algorithm>

#include "api_internal.h"

namespace harmony {

std::string list_topic(const std::string &workspace) {
    return "conversation_list:" + workspace;
}

std::string messages_topic(const std::string &conversation) {
    return "conversation_messages:" + conversation;
}

void Hub::closed(const std::shared_ptr<WebSocketPeer> &peer) {
    std::lock_guard<std::mutex> lock(mutex_);
    for (auto &[topic, peers] : topics_) {
        peers.erase(std::remove_if(peers.begin(), peers.end(),
                                   [&](const std::weak_ptr<WebSocketPeer> &held) {
                                       auto alive = held.lock();
                                       return !alive || alive == peer;
                                   }),
                    peers.end());
    }
}

void Hub::subscribe(const std::shared_ptr<WebSocketPeer> &peer, const std::string &topic) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto &peers = topics_[topic];
    for (const auto &held : peers) {
        if (held.lock() == peer) {
            return;
        }
    }
    peers.push_back(peer);
}

void Hub::unsubscribe(const std::shared_ptr<WebSocketPeer> &peer, const std::string &topic) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = topics_.find(topic);
    if (found == topics_.end()) {
        return;
    }
    auto &peers = found->second;
    peers.erase(std::remove_if(peers.begin(), peers.end(),
                               [&](const std::weak_ptr<WebSocketPeer> &held) {
                                   auto alive = held.lock();
                                   return !alive || alive == peer;
                               }),
                peers.end());
}

void Hub::publish(const std::string &topic, const std::string &event, const json &data) {
    std::vector<std::shared_ptr<WebSocketPeer>> targets;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        auto found = topics_.find(topic);
        if (found == topics_.end()) {
            return;
        }
        for (const auto &held : found->second) {
            if (auto alive = held.lock()) {
                targets.push_back(alive);
            }
        }
    }
    std::string text = json{{"type", "realtime.event"}, {"topic", topic}, {"event", event}, {"data", data}}
                           .dump(-1, ' ', false, json::error_handler_t::replace);
    for (const auto &peer : targets) {
        peer->send_text(text);
    }
}

}  // namespace harmony
