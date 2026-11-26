// The person's account, and the owner's controls over every account.

#include <cstdio>

#include "api_internal.h"
#include "subscriptions.h"

namespace harmony {

namespace {

json tier_json(const Tier &tier) {
    auto dollars = [](std::int64_t micros) { return micros < 0 ? json(nullptr) : json(micros / 1e6); };
    return {{"id", tier.id},
            {"name", tier.name},
            {"fiveHourDollars", dollars(tier.five_hour)},
            {"weeklyDollars", dollars(tier.weekly)},
            {"entitlements", tier.entitlements},
            {"storageGB", tier.storage < 0 ? json(nullptr) : json(tier.storage / 1e9)}};
}

}  // namespace

json account_json(Accounts &accounts, ApiContext &context) {
    json summary = accounts.summary(context.user);
    std::int64_t limit = accounts.storage_limit(context.user);
    summary["storage"] = {{"usedBytes", stored_bytes(context.store)},
                          {"limitBytes", limit < 0 ? json(nullptr) : json(limit)}};
    summary["subscription"] = accounts.subscription(context.user);
    summary["appAccountToken"] = accounts.apple_token(context.user);
    return summary;
}

std::optional<HttpResponse> handle_account_admin_routes(Accounts &accounts, ApiContext &context,
                                                        const HttpRequest &request,
                                                        const std::vector<std::string> &parts) {
    const std::string &method = request.method;
    if (parts.size() == 3 && parts[1] == "harmony" && parts[2] == "account" && method == "GET") {
        return ok_response(account_json(accounts, context));
    }
    if (parts.size() == 4 && parts[1] == "harmony" && parts[2] == "subscription" && parts[3] == "apple" &&
        method == "POST") {
        std::string error;
        std::optional<json> transaction =
            apple_signed_payload(json_text(body_json(request), "signedTransaction"), error);
        if (!transaction || !accounts.apply_apple(*transaction, context.user, error)) {
            return error_response(400, "invalid_purchase", "This purchase could not be applied: " + error + ".");
        }
        return ok_response(account_json(accounts, context));
    }
    if (parts.size() == 4 && parts[1] == "harmony" && parts[2] == "account" && parts[3] == "plan" &&
        context.owner) {
        if (method == "PUT" && !accounts.update(context.user, {{"tier", json_text(body_json(request), "tier")}})) {
            return error_response(404, "not_found", "No such tier.");
        }
        json plans = json::array();
        for (const Tier &tier : accounts.tiers()) {
            plans.push_back({{"id", tier.id}, {"name", tier.name}});
        }
        return ok_response({{"plans", plans}, {"account", account_json(accounts, context)}});
    }
    if (parts.size() == 3 && parts[1] == "harmony" && parts[2] == "timing" && method == "POST" && context.owner) {
        json body = body_json(request);
        std::string marks;
        if (body.contains("marks") && body["marks"].is_object()) {
            for (const auto &[name, value] : body["marks"].items()) {
                if (value.is_number()) {
                    marks += " " + name + "=" + std::to_string(value.get<long long>()) + "ms";
                }
            }
        }
        std::fprintf(stderr, "harmony-core: client %s %s %s%s\n", json_text(body, "platform").c_str(),
                     json_text(body, "conversationId").c_str(), json_text(body, "model").c_str(), marks.c_str());
        return ok_response(json::object());
    }
    if (parts.size() < 3 || parts[1] != "admin" || !context.owner) {
        return std::nullopt;
    }
    const std::string &area = parts[2];
    if (area == "accounts" && parts.size() == 3 && method == "GET") {
        return ok_response({{"accounts", accounts.list()}, {"entitlements", all_entitlements()}});
    }
    if (area == "accounts" && parts.size() == 4 && method == "PATCH") {
        if (!accounts.update(parts[3], body_json(request))) {
            return error_response(404, "not_found", "No such account or tier.");
        }
        return ok_response(accounts.summary(parts[3]));
    }
    if (area == "accounts" && parts.size() == 5 && parts[4] == "usage" && method == "DELETE") {
        accounts.reset_usage(parts[3]);
        return ok_response(accounts.summary(parts[3]));
    }
    if (area == "tiers" && parts.size() == 3 && method == "GET") {
        json out = json::array();
        for (const Tier &tier : accounts.tiers()) {
            out.push_back(tier_json(tier));
        }
        return ok_response({{"tiers", out}});
    }
    if (area == "tiers" && parts.size() == 4 && method == "PUT") {
        json body = body_json(request);
        body["id"] = parts[3];
        if (!accounts.save_tier(body)) {
            return error_response(400, "invalid_request", "That tier cannot be saved.");
        }
        return ok_response(json::object());
    }
    if (area == "promos" && parts.size() == 3 && method == "GET") {
        return ok_response({{"promos", accounts.promos()}});
    }
    if (area == "promos" && parts.size() == 3 && method == "PUT") {
        json body = body_json(request);
        std::string route = json_text(body, "route");
        if (route.empty() || !body.contains("percent") || !body["percent"].is_number_integer()) {
            return error_response(400, "invalid_request", "Expected {route, percent}.");
        }
        accounts.set_promo(route, body["percent"].get<std::int64_t>());
        return ok_response({{"promos", accounts.promos()}});
    }
    if (area == "model-classes" && parts.size() == 3 && (method == "GET" || method == "PUT")) {
        if (method == "PUT") {
            json body = body_json(request);
            static const std::set<std::string> known = {"", "free", "cheap", "medium", "high", "premium"};
            std::string prefix = json_text(body, "prefix");
            std::string placed = json_text(body, "class");
            if (prefix.empty() || !known.count(placed)) {
                return error_response(400, "invalid_request", "Expected {prefix, class}.");
            }
            accounts.set_class_override(prefix, placed);
        }
        return ok_response({{"classes", accounts.class_overrides()}});
    }
    if (area == "default-model" && parts.size() <= 4 && (method == "GET" || method == "PUT")) {
        std::string tier = parts.size() == 4 ? parts[3] : "";
        if (method == "PUT") {
            json body = body_json(request);
            if (json_text(body, "model").empty()) {
                return error_response(400, "invalid_request", "Expected {provider, model}.");
            }
            accounts.set_default_model(tier, json_text(body, "provider"), json_text(body, "model"));
        }
        auto [provider, model] = accounts.default_model(tier);
        return ok_response({{"provider", provider}, {"model", model}});
    }
    return std::nullopt;
}

}  // namespace harmony
