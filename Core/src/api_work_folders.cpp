// Work's folders: the directories Work chats run in, on the server or on a
// computer, and browsing for them. A chat keeps the folder it started in.

#include <algorithm>
#include <cstdlib>
#include <filesystem>

#include "api_internal.h"
#include "harmony/tunnel.h"

namespace harmony {
namespace {

namespace fs = std::filesystem;

struct WorkFolder {
    std::string id;
    std::string path;
    std::string device;
};

std::vector<WorkFolder> folders(const Store &store) {
    std::vector<WorkFolder> out;
    if (std::optional<Kten> list = store.setting("work.folders")) {
        for (const Kten &item : list->items()) {
            out.push_back({item.text_or("id"), item.text_or("path"), item.text_or("device")});
        }
    }
    return out;
}

bool save_folders(Store &store, const std::vector<WorkFolder> &list) {
    Kten value = Kten::list();
    for (const WorkFolder &folder : list) {
        value.push(Kten::object("WorkFolder")
                       .set("id", folder.id)
                       .set("path", folder.path)
                       .set("device", folder.device));
    }
    return store.set_setting("work.folders", value);
}

json folder_json(const WorkFolder &folder) {
    return {{"id", folder.id}, {"path", folder.path}, {"device", folder.device}};
}

json folders_json(const Store &store) {
    json list = json::array();
    for (const WorkFolder &folder : folders(store)) {
        list.push_back(folder_json(folder));
    }
    return list;
}

std::string home_directory() {
    const char *home = std::getenv("HOME");
    return home ? home : "/";
}

// The directories in `path` on this server, or an error.
json list_here(const std::string &requested, std::string &error) {
    std::error_code code;
    fs::path path = fs::weakly_canonical(requested.empty() ? home_directory() : requested, code);
    if (code || !fs::is_directory(path, code)) {
        error = "Not a folder: " + requested;
        return nullptr;
    }
    json entries = json::array();
    for (const fs::directory_entry &entry : fs::directory_iterator(path, code)) {
        std::string name = entry.path().filename().string();
        std::error_code ignored;
        if (!name.empty() && name[0] != '.' && entry.is_directory(ignored)) {
            entries.push_back(name);
        }
    }
    std::vector<std::string> sorted = entries.get<std::vector<std::string>>();
    std::sort(sorted.begin(), sorted.end(), [](const std::string &a, const std::string &b) {
        return std::lexicographical_compare(a.begin(), a.end(), b.begin(), b.end(), [](char x, char y) {
            return std::tolower(static_cast<unsigned char>(x)) < std::tolower(static_cast<unsigned char>(y));
        });
    });
    fs::path parent = path.parent_path();
    return {{"path", path.string()},
            {"parent", parent == path ? json(nullptr) : json(parent.string())},
            {"entries", sorted}};
}

// Runs a folder operation on a computer, which answers JSON or an error line.
json on_device(const std::string &device, const std::string &name, const std::string &path,
               std::string &error) {
    std::string output = Tunnel::shared().run(device, name, json{{"path", path}}.dump());
    json parsed = json::parse(output, nullptr, false);
    if (parsed.is_discarded() || !parsed.is_object()) {
        error = output;
        return nullptr;
    }
    if (parsed.contains("error")) {
        error = parsed.value("error", "The computer could not do that.");
        return nullptr;
    }
    return parsed;
}

}  // namespace

std::string work_folder(const Store &store, const std::string &conversation) {
    std::optional<Kten> folder = store.setting("work.folder." + conversation);
    return folder ? folder->text_or("path") : "";
}

std::optional<HttpResponse> handle_work_folder_routes(ApiContext &context, const HttpRequest &request,
                                                      const std::vector<std::string> &parts) {
    if (parts.size() < 4 || parts[1] != "harmony" || parts[2] != "work") {
        return std::nullopt;
    }
    Store &store = context.store;
    const std::string &method = request.method;
    const std::string &rest = parts[3];
    json body = method == "GET" ? json::object() : body_json(request);

    if (rest == "folders" && parts.size() == 4 && method == "GET") {
        return ok_response(folders_json(store));
    }
    if (rest == "folders" && parts.size() == 4 && method == "POST") {
        WorkFolder folder{store_new_id(), json_text(body, "path"), json_text(body, "device")};
        if (folder.path.empty()) {
            return error_response(400, "bad_request", "A folder needs a path.");
        }
        std::vector<WorkFolder> list = folders(store);
        auto same = std::find_if(list.begin(), list.end(), [&](const WorkFolder &known) {
            return known.path == folder.path && known.device == folder.device;
        });
        if (same != list.end()) {
            return ok_response(folder_json(*same));
        }
        list.insert(list.begin(), folder);
        if (!save_folders(store, list)) {
            return error_response(500, "store_failed", "Could not save the folder.");
        }
        return ok_response(folder_json(folder));
    }
    if (rest == "folders" && parts.size() == 5 && method == "DELETE") {
        std::vector<WorkFolder> list = folders(store);
        list.erase(std::remove_if(list.begin(), list.end(),
                                  [&](const WorkFolder &folder) { return folder.id == parts[4]; }),
                   list.end());
        if (!save_folders(store, list)) {
            return error_response(500, "store_failed", "Could not remove the folder.");
        }
        return ok_response(folders_json(store));
    }
    if ((rest == "browse" && method == "GET") || (rest == "mkdir" && method == "POST")) {
        std::string device = method == "GET" ? request.param("device") : json_text(body, "device");
        std::string path = method == "GET" ? request.param("path") : json_text(body, "path");
        std::string error;
        json listing;
        if (!device.empty()) {
            listing = on_device(device, rest == "browse" ? "list_directory" : "make_directory", path, error);
        } else if (rest == "mkdir") {
            std::error_code code;
            fs::create_directories(path, code);
            listing = code ? json(nullptr) : list_here(path, error);
            if (code) {
                error = "Could not create " + path + ": " + code.message();
            }
        } else {
            listing = list_here(path, error);
        }
        if (listing.is_null()) {
            return error_response(422, "folder_failed", error);
        }
        return ok_response(listing);
    }
    if (rest == "conversations" && parts.size() == 6 && parts[5] == "folder" && method == "PUT") {
        if (!store.set_setting("work.folder." + parts[4],
                               Kten::object("WorkFolder").set("path", json_text(body, "path")))) {
            return error_response(500, "store_failed", "Could not save the folder.");
        }
        return ok_response({{"path", json_text(body, "path")}});
    }
    return std::nullopt;
}

}  // namespace harmony
