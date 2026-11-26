// harmony-tunnel: serves Tunnel mode from this machine, the way the Mac app
// does from a Mac. It connects to the relay as an enrolled computer and runs
// the tools Work turns send it -- commands, grep searches with the linked
// ripgrep crates, and the whole-file reads, writes and deletes the core's file
// tools are built on -- answering each by id.
//
// Its credentials are the pairing the core answered, kept in
// ~/.harmony/tunnel-device.json (HARMONY_TUNNEL_DEVICE_FILE overrides): the
// computer's id, its key, and the relay's address. The file is read again
// before every connection, so pairing anew needs no restart.

#include <algorithm>
#include <atomic>
#include <cctype>
#include <chrono>
#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include "harmony/cancel.h"
#include "harmony/file_tools.h"
#include "harmony/paths.h"
#include "harmony/project_context.h"
#include "harmony/search.h"
#include "harmony/tools.h"
#include "harmony/tunnel.h"
#include "harmony/ws_client.h"
#include "third_party/nlohmann/json.hpp"

namespace {

namespace fs = std::filesystem;
using harmony::WebSocketClient;
using nlohmann::json;

struct Credentials {
    std::string device;
    std::string key;
    std::string relay_url;
};

std::string environment(const char *name) {
    const char *value = std::getenv(name);
    return value ? value : "";
}

std::string credentials_path() {
    std::string path = environment("HARMONY_TUNNEL_DEVICE_FILE");
    return path.empty() ? harmony::harmony_directory() + "/tunnel-device.json" : path;
}

// The pairing, in the shape the core's API answers it or the Mac app keeps it.
std::optional<Credentials> load_credentials(std::string &error) {
    std::optional<std::string> text = harmony::read_text_file(credentials_path());
    if (!text) {
        error = "no pairing at " + credentials_path() + "; pair this computer from Settings > Tunnel";
        return std::nullopt;
    }
    json saved = json::parse(*text, nullptr, false);
    if (!saved.is_object()) {
        error = credentials_path() + " is not JSON";
        return std::nullopt;
    }
    Credentials credentials;
    if (saved.contains("device") && saved["device"].is_object()) {
        credentials.device = saved["device"].value("id", "");
    } else {
        credentials.device = saved.value("deviceId", "");
    }
    credentials.key = saved.value("key", "");
    credentials.relay_url = saved.value("relayUrl", "");
    if (credentials.device.empty() || credentials.key.empty() || credentials.relay_url.empty()) {
        error = credentials_path() + " lacks the device id, key or relay address";
        return std::nullopt;
    }
    return credentials;
}

std::string home() {
    std::string value = environment("HOME");
    return value.empty() ? "/" : value;
}

// A path from a turn, from its folder when relative; empty means the folder
// itself, or home when the turn has none.
std::string here(const std::string &path) {
    std::string resolved = harmony::resolve_path(path);
    return resolved.empty() ? home() : resolved;
}

std::string error_reply(const std::string &message) {
    return json{{"error", message}}.dump();
}

std::string list_directory(const std::string &requested) {
    std::error_code code;
    fs::path path = fs::weakly_canonical(requested, code);
    if (code || !fs::is_directory(path, code)) {
        return error_reply("Not a folder: " + requested);
    }
    std::vector<std::string> entries;
    for (const fs::directory_entry &entry : fs::directory_iterator(path, code)) {
        std::string name = entry.path().filename().string();
        std::error_code ignored;
        if (!name.empty() && name[0] != '.' && entry.is_directory(ignored)) {
            entries.push_back(name);
        }
    }
    std::sort(entries.begin(), entries.end(), [](const std::string &a, const std::string &b) {
        return std::lexicographical_compare(a.begin(), a.end(), b.begin(), b.end(), [](char x, char y) {
            return std::tolower(static_cast<unsigned char>(x)) < std::tolower(static_cast<unsigned char>(y));
        });
    });
    fs::path parent = path.parent_path();
    return json{{"path", path.string()},
                {"parent", parent == path ? json(nullptr) : json(parent.string())},
                {"entries", entries}}
        .dump();
}

// One tool, run in this thread's folder. The answers match the Mac app's.
std::string run_here(const std::string &name, const std::string &input) {
    if (std::optional<std::string> output = harmony::run_command_tool(name, input)) {
        return *output;
    }
    json args = json::parse(input, nullptr, false);
    auto text = [&args](const char *key) {
        return args.is_object() && args.contains(key) && args[key].is_string() ? args[key].get<std::string>()
                                                                              : std::string();
    };
    std::error_code code;
    if (name == "list_skills") {
        std::string project = text("project");
        return harmony::local_list_skills(here(project.empty() ? text("path") : project));
    }
    if (name == "find_agents") {
        return harmony::local_find_agents(here(text("path")));
    }
    if (name == "list_directory") {
        return list_directory(here(text("path")));
    }
    if (name == "grep") {
        return harmony::search_files(input);
    }
    if (name == "make_directory") {
        std::string path = here(text("path"));
        fs::create_directories(path, code);
        return code ? error_reply("Could not create " + path + ": " + code.message()) : list_directory(path);
    }
    if (name == "fs_read") {
        std::string path = here(text("path"));
        if (fs::is_directory(path, code)) {
            return error_reply(path + " is a folder. List it with a command instead.");
        }
        std::optional<std::string> contents = harmony::read_text_file(path);
        return contents ? json{{"content", *contents}}.dump(-1, ' ', false, json::error_handler_t::replace)
                        : error_reply("Could not read " + path + ": no such file.");
    }
    if (name == "fs_write") {
        std::string path = here(text("path"));
        fs::path parent = fs::path(path).parent_path();
        if (!parent.empty()) {
            fs::create_directories(parent, code);
        }
        std::ofstream file(path, std::ios::binary | std::ios::trunc);
        file << text("content");
        return file ? json{{"ok", true}}.dump() : error_reply("Could not write " + path + ".");
    }
    if (name == "fs_delete") {
        std::string path = here(text("path"));
        return fs::remove(path, code) ? json{{"ok", true}}.dump() : error_reply("Could not delete " + path + ".");
    }
    return "unknown tool: " + name;
}

// The tool calls running for the core, by id, so a stopped turn can stop them.
class Running {
public:
    std::shared_ptr<std::atomic<bool>> add(const std::string &id) {
        std::lock_guard<std::mutex> lock(mutex_);
        return calls_[id] = std::make_shared<std::atomic<bool>>(false);
    }
    void remove(const std::string &id) {
        std::lock_guard<std::mutex> lock(mutex_);
        calls_.erase(id);
    }
    void cancel(const std::string &id) {
        std::lock_guard<std::mutex> lock(mutex_);
        auto found = calls_.find(id);
        if (found != calls_.end()) {
            found->second->store(true);
            calls_.erase(found);
        }
    }
    void cancel_all() {
        std::lock_guard<std::mutex> lock(mutex_);
        for (auto &entry : calls_) {
            entry.second->store(true);
        }
        calls_.clear();
    }

private:
    std::mutex mutex_;
    std::map<std::string, std::shared_ptr<std::atomic<bool>>> calls_;
};

void serve(const std::shared_ptr<WebSocketClient> &relay) {
    auto running = std::make_shared<Running>();
    while (std::optional<std::string> text = relay->receive()) {
        json message = json::parse(*text, nullptr, false);
        if (!message.is_object()) {
            continue;
        }
        std::string type = message.value("type", "");
        std::string id = message.value("id", "");
        if (type == "cancel") {
            running->cancel(id);
            continue;
        }
        if (type != "tool") {
            continue;
        }
        std::string name = message.value("name", "");
        std::string input = message.value("input", "");
        std::string folder = message.value("cwd", "");
        std::shared_ptr<std::atomic<bool>> stopped = running->add(id);
        std::thread([relay, running, stopped, id, name, input, folder] {
            std::string output;
            {
                harmony::TunnelRoute route("", folder);
                harmony::CancelScope scope([stopped] { return stopped->load(); });
                output = run_here(name, input);
            }
            if (stopped->load()) {
                return;
            }
            running->remove(id);
            relay->send_text(
                json{{"type", "result"}, {"id", id}, {"output", output}}.dump(-1, ' ', false,
                                                                              json::error_handler_t::replace));
        }).detach();
    }
    // The core gave up on these when the relay dropped; no one is left to answer.
    running->cancel_all();
}

}  // namespace

int main() {
    std::signal(SIGPIPE, SIG_IGN);
    std::cout << std::unitbuf;
    int delay = 1;
    while (true) {
        std::string error;
        std::optional<Credentials> credentials = load_credentials(error);
        std::shared_ptr<WebSocketClient> relay;
        if (credentials) {
            relay = WebSocketClient::connect(credentials->relay_url + "/relay?role=device&id=" +
                                                 credentials->device + "&key=" + credentials->key,
                                             error);
        }
        if (!relay) {
            std::cerr << "harmony-tunnel: " << error << std::endl;
            std::this_thread::sleep_for(std::chrono::seconds(delay));
            delay = std::min(delay * 2, 30);
            continue;
        }
        delay = 1;
        std::cout << "harmony-tunnel: online as " << credentials->device << std::endl;
        std::thread([relay] {
            while (relay->ping()) {
                std::this_thread::sleep_for(std::chrono::seconds(20));
                if (relay->idle_seconds() > 60) {
                    relay->close();
                }
            }
        }).detach();
        serve(relay);
        std::cout << "harmony-tunnel: lost the relay" << std::endl;
    }
}
