// The owner's developer page: entitlement overrides, trying their own limits,
// simulated usage, and a line in the server log on demand.

#include <cstdio>

#include "api_internal.h"

namespace harmony {

namespace {

json developer_state(Accounts &accounts, ApiContext &context) {
    json plans = json::array();
    for (const Tier &tier : accounts.tiers()) {
        plans.push_back({{"id", tier.id}, {"name", tier.name}});
    }
    return {{"userId", context.user},
            {"account", account_json(accounts, context)},
            {"overrides", accounts.overrides(context.user)},
            {"entitlements", all_entitlements()},
            {"plans", plans}};
}

}  // namespace

std::optional<HttpResponse> handle_developer_routes(Accounts &accounts, ApiContext &context,
                                                    const HttpRequest &request,
                                                    const std::vector<std::string> &parts) {
    if (parts.size() < 3 || parts[1] != "harmony" || parts[2] != "developer" || !context.owner) {
        return std::nullopt;
    }
    const std::string &method = request.method;
    std::string area = parts.size() > 3 ? parts[3] : "";
    if (parts.size() == 3 && method == "GET") {
        return ok_response(developer_state(accounts, context));
    }
    if (parts.size() == 3 && method == "PATCH") {
        json body = body_json(request);
        json patch = json::object();
        for (const char *key : {"grant", "revoke", "clear", "enforce", "tier"}) {
            if (body.contains(key)) {
                patch[key] = body[key];
            }
        }
        if (!accounts.update(context.user, patch)) {
            return error_response(404, "not_found", "No such tier.");
        }
        return ok_response(developer_state(accounts, context));
    }
    if (area == "usage" && method == "PUT") {
        json body = body_json(request);
        double percent = body.value("percent", 0.0);
        if (!accounts.simulate_usage(context.user, json_text(body, "window"), percent)) {
            return error_response(400, "invalid_request", "That window has no limit to simulate.");
        }
        return ok_response(developer_state(accounts, context));
    }
    if (area == "usage" && method == "DELETE") {
        accounts.reset_usage(context.user);
        return ok_response(developer_state(accounts, context));
    }
    if (area == "log" && method == "POST") {
        json body = body_json(request);
        std::fprintf(stderr, "harmony-core: developer %s: %s\n", json_text(body, "level").c_str(),
                     json_text(body, "message").c_str());
        return ok_response(json::object());
    }
    return std::nullopt;
}

}  // namespace harmony
