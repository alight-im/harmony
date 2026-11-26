#include <algorithm>
#include <cctype>

#include "api_internal.h"

namespace harmony {
namespace {

std::string host_name(const std::string &header) {
    std::string host = header;
    if (!host.empty() && host.front() == '[') {
        return host.substr(0, host.find(']') + 1);
    }
    return host.substr(0, host.find(':'));
}

bool ip_literal(const std::string &host) {
    if (host.size() > 2 && host.front() == '[' && host.back() == ']') {
        return true;
    }
    return !host.empty() && std::all_of(host.begin(), host.end(), [](unsigned char c) {
        return std::isdigit(c) || c == '.';
    });
}

bool same_secret(const std::string &given, const std::string &expected) {
    unsigned char difference = given.size() == expected.size() ? 0 : 1;
    for (std::size_t index = 0; index < given.size(); ++index) {
        difference |= static_cast<unsigned char>(given[index] ^ expected[index % expected.size()]);
    }
    return difference == 0;
}

bool listed(const std::vector<std::string> &values, const std::string &value) {
    return std::find(values.begin(), values.end(), value) != values.end();
}

}  // namespace

bool loopback_host(const std::string &host) {
    return host == "localhost" || host == "::1" || host == "[::1]" || host.rfind("127.", 0) == 0;
}

std::optional<HttpResponse> refuse_request(const AccessPolicy &policy, HttpRequest &request) {
    std::string origin = request.header("origin");
    if (!origin.empty() && !listed(policy.origins, origin)) {
        return error_response(403, "forbidden", "Requests from web pages are not accepted.");
    }
    std::string host = host_name(request.header("host"));
    std::transform(host.begin(), host.end(), host.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    if (!host.empty() && host != "localhost" && !ip_literal(host) && !listed(policy.hosts, host)) {
        return error_response(403, "forbidden", "Unknown host " + host + ".");
    }
    request.user.clear();
    if (policy.token.empty() && !(policy.clerk && policy.clerk->enabled())) {
        request.user = owner_user();
        return std::nullopt;
    }
    std::string authorization = request.header("authorization");
    std::string token = authorization.rfind("Bearer ", 0) == 0 ? authorization.substr(7) : "";
    if (!token.empty() && !policy.token.empty() && same_secret(token, policy.token)) {
        request.user = owner_user();
    } else if (!token.empty() && policy.clerk) {
        std::string user = policy.clerk->verify(token);
        request.user = !user.empty() && user == policy.owner ? owner_user() : user;
    }
    // A file's id is its capability: image views load it without headers.
    bool file = request.method == "GET" && (request.path.rfind("/api/files/", 0) == 0 ||
                                            request.path.rfind("/api/exports/", 0) == 0);
    // Apple signs its notifications; the signature is checked instead.
    bool apple = request.method == "POST" && request.path == "/api/apple/notifications";
    if (request.user.empty() && !file && !apple) {
        return error_response(401, "unauthorized", "A valid token is required.");
    }
    return std::nullopt;
}

}  // namespace harmony
