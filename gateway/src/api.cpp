// The routes the gateway serves.
#include <memory>

#include "exchange.h"
#include "worker.h"

namespace gateway {
namespace {

void refuse(Responder &connection, int status, std::string_view message, std::string_view type) {
    std::string body = "{\"error\":{\"message\":";
    append_string(body, message);
    body += ",\"type\":";
    append_string(body, type);
    body += "}}";
    connection.reply_json(status, body);
}

bool authorized(const Worker &worker, const Request &request) {
    std::string_view header = request.header("authorization");
    constexpr std::string_view scheme = "Bearer ";
    if (header.size() <= scheme.size() || header.substr(0, scheme.size()) != scheme) {
        return false;
    }
    return const_cast<Worker &>(worker).shared().registry.authorized(header.substr(scheme.size()));
}

// Answers later, if the client is still there.
std::function<void(std::string)> later(Responder &connection) {
    std::weak_ptr<Responder> weak = connection.handle();
    return [weak](std::string json) {
        if (auto alive = weak.lock(); alive && alive->open()) {
            alive->reply_json(200, json);
        }
    };
}

void responses(Worker &worker, Responder &connection, Request &request) {
    Element root;
    simdjson::dom::parser &parser = scratch_parser();
    if (parser.parse(request.body).get(root) != simdjson::SUCCESS || !root.is_object()) {
        refuse(connection, 400, "The body must be a JSON object.", "invalid_request_error");
        return;
    }
    std::string model(text(root, "model"));
    bool stream = boolean(root, "stream");
    Element input;
    if (model.empty() || !member(root, "input", input)) {
        refuse(connection, 400, "model and input are required.", "invalid_request_error");
        return;
    }
    Shared &shared = worker.shared();
    std::vector<Target> targets = resolve(shared.registry, shared.catalog, model);
    if (targets.empty()) {
        refuse(connection, 404, "No configured provider serves " + model + ".", "invalid_request_error");
        return;
    }
    auto exchange = std::make_unique<Exchange>(worker, connection, request, std::move(targets), stream);
    Exchange *running = exchange.get();
    connection.attach(std::move(exchange));
    running->begin();
}

}  // namespace

void handle(Worker &worker, Responder &connection, Request &request) {
    const std::string &path = request.path;
    bool get = request.method == "GET";
    if (path == "/health") {
        connection.reply_json(200, R"({"ok":true})");
        return;
    }
    if (path.rfind("/v1/", 0) != 0) {
        refuse(connection, 404, "Not found.", "invalid_request_error");
        return;
    }
    if (!authorized(worker, request)) {
        refuse(connection, 401, "A valid bearer token is required.", "authentication_error");
        return;
    }
    Shared &shared = worker.shared();
    bool force = request.query_param("refresh") == "1";
    if (path == "/v1/responses" && request.method == "POST") {
        responses(worker, connection, request);
    } else if (path == "/v1/models" && get) {
        std::weak_ptr<Responder> weak = connection.handle();
        worker.with_catalog([weak, &shared] {
            if (auto alive = weak.lock(); alive && alive->open()) {
                alive->reply_json(200, catalog_json(shared.catalog.models()));
            }
        });
    } else if (path == "/v1/quota" && get) {
        claude_quota(worker.upstream(), shared.registry, force, later(connection));
    } else if (path == "/v1/codex-usage" && get) {
        codex_usage(worker.upstream(), shared.registry, shared.codex_usage, force, later(connection));
    } else {
        refuse(connection, 404, "Not found.", "invalid_request_error");
    }
}

}  // namespace gateway
