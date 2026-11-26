// Crash reports the apps send on the launch after a crash, kept as files in
// ~/.harmony/logs/crashes so they can be read on the server.

#include <cstdio>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <iostream>

#include "api_internal.h"
#include "harmony/paths.h"

namespace harmony {

namespace fs = std::filesystem;

namespace {

constexpr std::size_t report_limit = 4 * 1024 * 1024;

// Keeps letters, digits, dots and dashes, so a name from the app stays a name.
std::string file_part(const std::string &text) {
    std::string out;
    for (char c : text.substr(0, 80)) {
        out += std::isalnum(static_cast<unsigned char>(c)) || c == '.' || c == '-' ? c : '_';
    }
    return out.empty() ? "report" : out;
}

}  // namespace

std::optional<HttpResponse> handle_crash_routes(ApiContext &context, const HttpRequest &request,
                                                const std::vector<std::string> &parts) {
    if (parts.size() != 3 || parts[1] != "harmony" || parts[2] != "crashes" || request.method != "POST") {
        return std::nullopt;
    }
    json body = body_json(request);
    std::string report = json_text(body, "report");
    if (report.empty()) {
        return error_response(400, "invalid_request", "Expected a report.");
    }
    if (report.size() > report_limit) {
        report.resize(report_limit);
    }
    fs::path folder = fs::path(harmony_directory()) / "logs" / "crashes";
    std::error_code error;
    fs::create_directories(folder, error);
    std::time_t now = std::time(nullptr);
    char stamp[32];
    std::strftime(stamp, sizeof stamp, "%Y-%m-%d-%H%M%S", std::localtime(&now));
    fs::path path = folder / (std::string(stamp) + "-" + file_part(json_text(body, "source")) + ".txt");
    std::ofstream out(path, std::ios::binary);
    out << "User: " << context.user << "\n";
    if (std::string chat = json_text(body, "chat"); !chat.empty()) {
        std::optional<Conversation> conversation = context.store.conversation(chat);
        out << "Chat on screen: " << chat << (conversation ? " \"" + conversation->title + "\"" : "") << "\n";
    }
    out << "\n" << report;
    out.close();
    if (!out) {
        return error_response(500, "storage_failed", "Cannot save the report.");
    }
    std::cerr << "harmony-api: crash report saved to " << path.string() << "\n";
    return ok_response(json::object());
}

}  // namespace harmony
