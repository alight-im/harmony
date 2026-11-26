// Tunnel mode's API: the computers enrolled to run Work's tools, which one Work
// uses, and pairing a computer by a short code the phone scans or types.

#include <algorithm>

#include "api_internal.h"
#include "harmony/encoding.h"
#include "harmony/tunnel.h"

namespace harmony {
namespace {

constexpr std::int64_t pairing_lifetime_ms = 10 * 60 * 1000;

struct TunnelDevice {
    std::string id;
    std::string name;
    std::int64_t created = 0;
};

struct Pairing {
    std::string name;
    std::int64_t expires = 0;
    std::string device;
    // Set when the computer showing the code is already enrolled.
    std::string existing;
    bool already = false;
};

std::mutex pairing_mutex;
std::map<std::string, Pairing> pairings;

std::vector<TunnelDevice> devices(const Store &store) {
    std::vector<TunnelDevice> out;
    std::optional<Kten> list = store.setting("tunnel.devices");
    if (!list) {
        return out;
    }
    for (const Kten &item : list->items()) {
        out.push_back({item.text_or("id"), item.text_or("name"), item.int_or("created")});
    }
    return out;
}

bool save_devices(Store &store, const std::vector<TunnelDevice> &list) {
    Kten value = Kten::list();
    for (const TunnelDevice &device : list) {
        value.push(Kten::object("TunnelDevice")
                       .set("id", device.id)
                       .set("name", device.name)
                       .set("created", device.created));
    }
    return store.set_setting("tunnel.devices", value);
}

bool set_target(Store &store, const std::string &device) {
    return store.set_setting("work.target", Kten::object("WorkTarget").set("device", device));
}

json device_json(const TunnelDevice &device) {
    return {{"id", device.id},
            {"name", device.name},
            {"online", Tunnel::shared().online(device.id)},
            {"createdAt", device.created}};
}

std::optional<TunnelDevice> enroll(Store &store, const std::string &name) {
    TunnelDevice device{store_new_id(), name.empty() ? "Computer" : name, store_now()};
    std::vector<TunnelDevice> list = devices(store);
    list.push_back(device);
    if (!save_devices(store, list) || !set_target(store, device.id)) {
        return std::nullopt;
    }
    return device;
}

std::optional<TunnelDevice> known_device(const Store &store, const std::string &id) {
    for (const TunnelDevice &device : devices(store)) {
        if (!id.empty() && device.id == id) {
            return device;
        }
    }
    return std::nullopt;
}

json credentials_json(const TunnelDevice &device) {
    const TunnelConfig &config = Tunnel::shared().config();
    return {{"device", device_json(device)},
            {"key", tunnel_device_key(config.secret, device.id)},
            {"relayUrl", config.public_url}};
}

std::string fresh_code() {
    std::string hex = random_hex(4);
    unsigned long value = std::stoul(hex, nullptr, 16) % 1000000;
    std::string code = std::to_string(value);
    return std::string(6 - code.size(), '0') + code;
}

void drop_expired(std::int64_t now) {
    for (auto it = pairings.begin(); it != pairings.end();) {
        it = it->second.expires < now ? pairings.erase(it) : std::next(it);
    }
}

json state_json(const Store &store) {
    json list = json::array();
    for (const TunnelDevice &device : devices(store)) {
        list.push_back(device_json(device));
    }
    std::string target = work_device(store);
    return {{"enabled", Tunnel::shared().enabled()},
            {"relayUrl", Tunnel::shared().config().public_url},
            {"devices", list},
            {"target", target.empty() ? json(nullptr) : json(target)}};
}

}  // namespace

std::string work_device(const Store &store) {
    std::optional<Kten> target = store.setting("work.target");
    std::string id = target ? target->text_or("device") : "";
    for (const TunnelDevice &device : devices(store)) {
        if (device.id == id) {
            return id;
        }
    }
    return "";
}

std::string work_device_name(const Store &store) {
    std::string id = work_device(store);
    for (const TunnelDevice &device : devices(store)) {
        if (device.id == id) {
            return device.name;
        }
    }
    return "";
}

static std::optional<HttpResponse> tunnel_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts) {
    if (parts.size() < 3 || parts[1] != "harmony" || parts[2] != "tunnel") {
        return std::nullopt;
    }
    Store &store = context.store;
    const std::string &method = request.method;
    std::string rest = parts.size() > 3 ? parts[3] : "";
    bool unavailable = !Tunnel::shared().enabled();

    if (rest.empty() && method == "GET") {
        return ok_response(state_json(store));
    }
    if (rest == "target" && method == "PUT") {
        json body = body_json(request);
        std::string device = body.contains("device") && body["device"].is_string()
                                 ? body["device"].get<std::string>()
                                 : "";
        std::vector<TunnelDevice> list = devices(store);
        if (!device.empty() && std::none_of(list.begin(), list.end(),
                                            [&](const TunnelDevice &d) { return d.id == device; })) {
            return error_response(404, "not_found", "No such computer.");
        }
        if (!set_target(store, device)) {
            return error_response(500, "store_failed", "Could not save the target.");
        }
        return ok_response(state_json(store));
    }
    if (unavailable && method != "GET" && method != "DELETE") {
        return error_response(409, "tunnel_disabled", "Tunnel mode is not set up on the server.");
    }
    if (rest == "devices" && parts.size() == 4 && method == "POST") {
        json body = body_json(request);
        std::optional<TunnelDevice> device = known_device(store, json_text(body, "device"));
        if (device ? !set_target(store, device->id) : !(device = enroll(store, json_text(body, "name")))) {
            return error_response(500, "store_failed", "Could not enroll the computer.");
        }
        return ok_response(credentials_json(*device));
    }
    if (rest == "devices" && parts.size() == 5 && method == "DELETE") {
        std::vector<TunnelDevice> list = devices(store);
        list.erase(std::remove_if(list.begin(), list.end(),
                                  [&](const TunnelDevice &d) { return d.id == parts[4]; }),
                   list.end());
        if (!save_devices(store, list)) {
            return error_response(500, "store_failed", "Could not remove the computer.");
        }
        return ok_response(state_json(store));
    }
    if (rest == "pairing" && parts.size() == 4 && method == "POST") {
        std::lock_guard<std::mutex> lock(pairing_mutex);
        std::int64_t now = store_now();
        drop_expired(now);
        std::string code = fresh_code();
        while (pairings.count(code)) {
            code = fresh_code();
        }
        json body = body_json(request);
        std::optional<TunnelDevice> existing = known_device(store, json_text(body, "device"));
        pairings[code] = {json_text(body, "name"), now + pairing_lifetime_ms, "", existing ? existing->id : "",
                          false};
        return ok_response({{"code", code}, {"expiresAt", now + pairing_lifetime_ms}});
    }
    if (rest == "pairing" && parts.size() == 5 && method == "GET") {
        std::lock_guard<std::mutex> lock(pairing_mutex);
        drop_expired(store_now());
        auto found = pairings.find(parts[4]);
        if (found == pairings.end()) {
            return error_response(404, "expired", "The pairing code expired.");
        }
        if (found->second.device.empty()) {
            return ok_response({{"status", "waiting"}});
        }
        for (const TunnelDevice &device : devices(store)) {
            if (device.id == found->second.device) {
                json out = credentials_json(device);
                out["status"] = "paired";
                out["alreadyConnected"] = found->second.already;
                pairings.erase(found);
                return ok_response(out);
            }
        }
        return error_response(404, "expired", "The pairing code expired.");
    }
    if (rest == "pair" && parts.size() == 4 && method == "POST") {
        std::string code = json_text(body_json(request), "code");
        code.erase(std::remove_if(code.begin(), code.end(), [](char c) { return c < '0' || c > '9'; }),
                   code.end());
        std::lock_guard<std::mutex> lock(pairing_mutex);
        drop_expired(store_now());
        auto found = pairings.find(code);
        if (found == pairings.end() || !found->second.device.empty()) {
            return error_response(404, "invalid_code", "That code is wrong or expired.");
        }
        std::optional<TunnelDevice> device = known_device(store, found->second.existing);
        bool already = device.has_value();
        if (already ? !set_target(store, device->id) : !(device = enroll(store, found->second.name))) {
            return error_response(500, "store_failed", "Could not enroll the computer.");
        }
        found->second.device = device->id;
        found->second.already = already;
        return ok_response({{"device", device_json(*device)}, {"alreadyConnected", already}});
    }
    return std::nullopt;
}

std::optional<HttpResponse> handle_tunnel_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts) {
    std::optional<HttpResponse> response = tunnel_routes(context, request, parts);
    if (response && response->status == 200 && request.method != "GET") {
        context.hub.publish(user_topic(), "tunnel_updated", json::object());
    }
    return response;
}

}  // namespace harmony
