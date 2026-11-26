#include "harmony/api.h"

#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <set>
#include <sstream>

#include "api_internal.h"
#include "model_names.h"
#include "subscriptions.h"
#include "harmony/compaction.h"
#include "harmony/encoding.h"
#include "harmony/paths.h"
#include "harmony/tools.h"
#include "harmony/tunnel.h"

namespace harmony {
namespace {

std::vector<std::string> split_path(const std::string &path) {
    std::vector<std::string> parts;
    std::size_t start = 1;
    while (start <= path.size()) {
        std::size_t end = path.find('/', start);
        std::string part = path.substr(start, end == std::string::npos ? std::string::npos : end - start);
        if (!part.empty()) {
            parts.push_back(part);
        }
        if (end == std::string::npos) {
            break;
        }
        start = end + 1;
    }
    return parts;
}

std::string guest_instructions(const ApiContext &context) {
    std::string abilities;
    if (context.entitled(entitlement::artifacts)) {
        abilities += "Harmony can make artifacts for documents, code and anything else the person will "
                     "want to open, copy or keep on its own, because a piece they will reuse is easier to "
                     "work with outside the flow of the conversation. Short answers stay in the reply. ";
    }
    if (context.entitled(entitlement::files)) {
        abilities += "Harmony can read the files the person attaches, and reads them before answering "
                     "about them, because an answer built on the actual file is the one they need. ";
    }
    std::string text = chat_persona();
    if (context.entitled(entitlement::web)) {
        text += "\n\n" + chat_research_guidance();
    }
    if (!abilities.empty()) {
        abilities.pop_back();
        text += "\n\n<what_harmony_can_do>\n\n" + abilities + "\n\n</what_harmony_can_do>";
    }
    return text;
}

// Which model is answering, from the catalog's names, so it does not guess.
std::string model_identity(ModelCatalog &catalog, const ModelRoute &route) {
    std::string name = pretty_model_name(route.model);
    std::string group;
    for (const json &provider : catalog.providers().value("providers", json::array())) {
        if (provider.value("id", "") != route.provider) {
            continue;
        }
        for (const json &model : provider.value("models", json::array())) {
            if (model.value("id", "") == route.model) {
                name = model.value("name", name);
                group = model.value("namespace", "");
            }
        }
    }
    std::string full = group.empty() || name.starts_with(group) ? name : group + " " + name;
    return "\n\nThe model answering is " + full + " (" + route.model +
           "). When asked which model you are, say that, and never claim to be another model.";
}

// Why a request is refused to someone who is not the owner, or empty.
std::string refusal(const ApiContext &context, const HttpRequest &request, const std::vector<std::string> &parts) {
    const std::string &area = parts.size() > 1 ? parts[1] : "";
    const std::string &part = parts.size() > 2 ? parts[2] : "";
    if (area == "quota" || area == "server" || area == "admin") {
        return "Only the owner of this server can do that.";
    }
    const char *needed = nullptr;
    if (area == "harmony" && part == "tunnel") {
        needed = entitlement::tunnel;
    } else if (area == "harmony" && part == "work") {
        needed = entitlement::work;
    } else if (area == "harmony" && part == "memory") {
        needed = entitlement::memory;
    } else if (area == "workspaces" && parts.back() == "attachments" && request.method == "POST") {
        needed = entitlement::files;
    } else if (area == "library" && part == "texts" && request.method == "POST") {
        needed = entitlement::files;
    } else if (area == "workspaces" && parts.back().ends_with("-model-route")) {
        needed = entitlement::model_settings;
    } else if ((area == "harmony" && part == "memory" && parts.size() > 3 && parts[3] == "backfill") ||
               (area == "library" && part == "backfill")) {
        needed = entitlement::backfill;
    } else if (area == "voice") {
        needed = entitlement::voice;
    }
    return needed && !context.entitled(needed) ? "Your plan does not include this." : "";
}

}  // namespace

ModelRoute ApiContext::workspace_route(const std::string &kind, const std::string &workspace) const {
    ModelRoute route = route_from_kten(store.setting("route." + kind + "." + workspace));
    if (!route.provider.empty() && !gateway.backend(route.provider)) {
        return {};
    }
    return route;
}

ModelRoute ApiContext::default_route(const std::string &workspace) const {
    auto [provider, model] = accounts.default_model_for(user);
    ModelRoute fallback = model.empty() ? ModelRoute{gateway.default_provider(), gateway.default_model()}
                                        : ModelRoute{provider, model};
    for (const ModelRoute &route : {workspace_route("chat", "home"), workspace_route("chat", workspace)}) {
        if (!route.empty() && entitled(accounts.model_class(route.provider, route.model))) {
            ModelRoute selected = route;
            prefer_owner_subscription(selected.provider, selected.model);
            return selected;
        }
    }
    prefer_owner_subscription(fallback.provider, fallback.model);
    return fallback;
}

void ApiContext::prefer_owner_subscription(std::string &provider, std::string &model) const {
    if (user == owner_user() && provider == "openrouter" && model == "openai/gpt-6.1-sol") {
        provider = "gateway";
        model = "codex:gpt-6.1-sol";
    }
}

std::string ApiContext::home_reasoning() const {
    std::optional<Kten> saved = store.setting("reasoning.chat.home");
    return saved ? saved->text_or("level") : "";
}

void ApiContext::set_home(const ModelRoute &route, const std::string &reasoning) {
    json patch = json::object();
    if (!route.empty()) {
        store.set_setting("route.chat.home", route_kten(route));
        patch["modelRoute"] = route_json(route);
    }
    if (!reasoning.empty()) {
        store.set_setting("reasoning.chat.home", Kten::object("Reasoning").set("level", reasoning));
        patch["thinkingVariant"] = reasoning;
    }
    hub.publish(user_topic(), "home_model_updated", patch);
}

void ApiContext::resolve_model(std::string &provider, std::string &model) const {
    if (!entitled(entitlement::model_settings)) {
        std::tie(provider, model) = accounts.background_model_for(user);
    }
    if (!entitled(accounts.model_class(provider, model))) {
        std::tie(provider, model) = accounts.default_model_for(user);
    }
    prefer_owner_subscription(provider, model);
    if (!provider.empty() && !gateway.backend(provider)) {
        provider = gateway.default_provider();
        model = gateway.default_model();
    }
}

std::string ApiContext::ask(const ModelRoute &route, const std::string &system,
                            const std::string &prompt, const std::string &reasoning) const {
    Request request;
    request.provider = route.provider;
    request.model = route.model;
    resolve_model(request.provider, request.model);
    // Some models always reason and refuse a request that turns reasoning
    // off; an instant request to one gets the lowest level instead.
    static std::mutex always_reason_mutex;
    static std::set<std::string> always_reason;
    std::string model_key = request.provider + "/" + request.model;
    auto reason_minimally = [&] { request.reasoning = "minimal"; };
    request.reasoning = reasoning;
    if (request.reasoning == "instant") {
        std::lock_guard<std::mutex> lock(always_reason_mutex);
        if (always_reason.count(model_key)) {
            reason_minimally();
        }
    }
    Message instructions;
    instructions.role = Role::System;
    instructions.content = system;
    request.messages = {instructions, user_message(prompt)};
    GenerateResult result = gateway.generate(request);
    accounts.charge(user, request.provider, request.model, result.response.usage);
    if (!result.ok && request.reasoning == "instant" && result.error.kind == AIError::Kind::Status &&
        result.error.status == 400 && result.error.detail.find("easoning is mandatory") != std::string::npos) {
        {
            std::lock_guard<std::mutex> lock(always_reason_mutex);
            always_reason.insert(model_key);
        }
        reason_minimally();
        result = gateway.generate(request);
        accounts.charge(user, request.provider, request.model, result.response.usage);
    }
    if (!result.ok) {
        std::cerr << "harmony-api: " << ai_error_text(result.error) << "\n";
        return "";
    }
    return first_text(result.response.outputs);
}

std::string ApiContext::ask_tools(const ModelRoute &route, const std::string &system,
                                  const std::string &prompt, const std::vector<ToolDef> &tools,
                                  const std::function<ToolResult(const ToolCall &)> &run,
                                  const std::string &reasoning) const {
    Request request;
    request.provider = route.provider;
    request.model = route.model;
    resolve_model(request.provider, request.model);
    request.reasoning = reasoning;
    request.tools = tools;
    Message instructions;
    instructions.role = Role::System;
    instructions.content = system;
    request.messages = {instructions, user_message(prompt)};
    // A background loop, so its rounds are few: a handful of page edits, then
    // the final document. The cap guards against a model that never settles.
    for (int round = 0; round < 12; ++round) {
        GenerateResult result = gateway.generate(request);
        accounts.charge(user, request.provider, request.model, result.response.usage);
        if (!result.ok) {
            std::cerr << "harmony-api: " << ai_error_text(result.error) << "\n";
            return "";
        }
        if (!outputs_have_call(result.response.outputs)) {
            return first_text(result.response.outputs);
        }
        request.messages.push_back(assistant_message(result.response.outputs));
        std::vector<ToolResult> results;
        for (const Output &output : result.response.outputs) {
            if (output.kind == Output::Kind::Call) {
                results.push_back(run(output.call));
            }
        }
        request.messages.push_back(tool_results_message(std::move(results)));
    }
    return "";
}

std::vector<Message> ApiContext::preamble(const std::string &workspace, const ModelRoute &route) const {
    bool work = is_work_project(store, workspace);
    std::string text = work ? work_instructions() : guest_instructions(*this);
    if (!route.model.empty()) {
        text += model_identity(catalog, route);
    }
    std::optional<Kten> preferences = store.setting("preferences");
    std::string custom = preferences ? preferences->text_or("content") : "";
    if (!custom.empty()) {
        text += "\n\nThe person's instructions for you:\n" + custom;
    }
    if (work) {
        text += "\n\nThis is Work, for software and engineering tasks. What you remember about the "
                "person is left out to keep the context lean; call read_memory when it would help.";
        text += memory_instructions(store);
        if (std::string computer = work_device_name(store); !computer.empty()) {
            text += " Your file and command tools run on the person's computer, \"" + computer +
                    "\", not on a server.";
        }
    } else {
        text += memory_instructions(store);
        if (std::string memory = remembered(store); !memory.empty()) {
            text += "\n\nWhat Harmony remembers about the person:\n" + memory;
        }
    }
    if (std::optional<Project> project = store.project(workspace)) {
        if (!project->instructions.empty()) {
            text += "\n\nThis conversation is in the project \"" + project->name +
                    "\", whose goal is: " + project->instructions;
        }
        std::optional<Kten> state = store.setting("state." + workspace);
        std::string state_text = state ? state->text_or("document") : "";
        if (!state_text.empty()) {
            text += "\n\nWhere the project stands:\n" + state_text;
        }
    }
    Message message;
    message.role = Role::System;
    message.content = text;
    return {message};
}

std::optional<Attachment> ApiContext::file(const std::string &id, bool with_data) const {
    if (!store_valid_id(id)) {
        return std::nullopt;
    }
    std::optional<Kten> record = store.setting("file." + id);
    if (!record) {
        return std::nullopt;
    }
    Attachment attachment;
    attachment.id = id;
    attachment.filename = record->text_or("filename");
    attachment.mime = record->text_or("mime");
    attachment.size = record->int_or("size");
    if (with_data) {
        std::ifstream in(store.files_directory() + "/" + id, std::ios::binary);
        std::ostringstream bytes;
        bytes << in.rdbuf();
        attachment.data = base64_encode(bytes.str());
    }
    return attachment;
}

Api::Api(Store &store, const Gateway &gateway, const std::vector<AgentDef> &agents,
         const AuthKeys &keys, std::string users_directory)
    : gateway_(gateway), agents_(agents), keys_(keys), users_directory_(std::move(users_directory)),
      catalog_(std::make_unique<ModelCatalog>(gateway)), accounts_(std::make_unique<Accounts>(store)),
      owner_(std::make_unique<ApiContext>(store, gateway, agents, keys, *catalog_, *accounts_, owner_user())) {
    accounts_->ensure(owner_user());
    exports_ = std::make_unique<Exports>(store, harmony_directory() + "/exports");
    ApiContext *owner = owner_.get();
    Tunnel::shared().on_change(
        [owner] { owner->hub.publish(user_topic(), "tunnel_updated", json::object()); });
    // Open every store now, so a file fetched by id alone is found after a restart.
    std::error_code error;
    for (const auto &entry : std::filesystem::directory_iterator(users_directory_, error)) {
        if (entry.is_directory()) {
            context(entry.path().filename().string());
        }
    }
    catalog_watch_ = std::jthread([this](std::stop_token stop) {
        std::string last = catalog_->providers().dump();
        std::unique_lock<std::mutex> lock(watch_mutex_);
        while (!watch_wake_.wait_for(lock, stop, std::chrono::minutes(10) + std::chrono::seconds(5),
                                     [] { return false; })) {
            lock.unlock();
            exports_->prune();
            std::string now = catalog_->providers().dump();
            if (now != last) {
                last = std::move(now);
                publish_account_changes();
            }
            lock.lock();
        }
    });
}

Api::~Api() = default;

std::vector<ApiContext *> Api::contexts() {
    std::vector<ApiContext *> out = {owner_.get()};
    std::lock_guard<std::mutex> lock(mutex_);
    for (const auto &[user, context] : users_) {
        out.push_back(context.get());
    }
    return out;
}

// App Store Server Notifications V2: renewals, expiries and refunds.
HttpResponse Api::apple_notification(const HttpRequest &request) {
    std::string error;
    std::optional<json> notice = apple_signed_payload(json_text(body_json(request), "signedPayload"), error);
    json data = notice ? notice->value("data", json::object()) : json::object();
    std::string signed_transaction = data.is_object() ? data.value("signedTransactionInfo", "") : "";
    std::optional<json> transaction =
        signed_transaction.empty() ? std::nullopt : apple_signed_payload(signed_transaction, error);
    if (!transaction || !accounts_->apply_apple(*transaction, "", error)) {
        std::cerr << "harmony-api: App Store notification not applied: " << error << "\n";
        return error_response(400, "invalid_notification", "Not applied.");
    }
    publish_account_changes();
    return ok_response(json::object());
}

HttpResponse Api::delete_account(ApiContext &context) {
    if (context.owner) {
        return error_response(400, "invalid_request", "The owner's account can't be deleted.");
    }
    if (accounts_->is_blocked(context.user)) {
        return error_response(403, "blocked", "Blocked accounts can export their data but can't be deleted.");
    }
    if (context.runner.active() > 0) {
        return error_response(409, "busy", "Wait for the reply in progress to finish, then try again.");
    }
    std::string user = context.user;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (auto found = users_.find(user); found != users_.end()) {
            retired_users_.push_back(std::move(found->second));
            users_.erase(found);
        }
        if (auto found = stores_.find(user); found != stores_.end()) {
            retired_stores_.push_back(std::move(found->second));
            stores_.erase(found);
        }
    }
    std::error_code error;
    std::filesystem::remove_all(users_directory_ + "/" + user, error);
    exports_->forget(user);
    accounts_->forget(user);
    if (error) {
        std::cerr << "harmony-api: removing " << user << "'s data: " << error.message() << "\n";
    }
    return ok_response(json::object());
}

void Api::publish_account_changes() {
    json providers = catalog_->providers();
    for (ApiContext *context : contexts()) {
        context->hub.publish(user_topic(), "account_updated",
                             {{"account", account_json(*accounts_, *context)},
                              {"providers", accounts_->allowed_providers(context->user, providers)}});
    }
}

ApiContext *Api::context(const std::string &user) {
    if (user == owner_user()) {
        return owner_.get();
    }
    if (user.empty()) {
        return nullptr;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = users_.find(user);
    if (found != users_.end()) {
        return found->second.get();
    }
    std::string error;
    std::unique_ptr<Store> store = Store::open(users_directory_ + "/" + user, error);
    if (!store) {
        std::cerr << "harmony-api: cannot open the store of " << user << ": " << error << "\n";
        return nullptr;
    }
    accounts_->ensure(user);
    auto context = std::make_unique<ApiContext>(*store, gateway_, agents_, keys_, *catalog_, *accounts_, user);
    ApiContext *opened = context.get();
    stores_[user] = std::move(store);
    users_[user] = std::move(context);
    return opened;
}

HttpResponse Api::handle(const HttpRequest &request) {
    std::vector<std::string> parts = split_path(request.path);
    if (parts.empty() || parts[0] != "api") {
        return error_response(404, "not_found", "Not found.");
    }
    std::string base = base_url_of(request.header("host"));
    if (parts.size() == 3 && parts[1] == "apple" && parts[2] == "notifications" && request.method == "POST") {
        return apple_notification(request);
    }
    if (parts.size() == 3 && parts[1] == "exports" && request.method == "GET") {
        return exports_->download(parts[2]).value_or(error_response(404, "not_found", "This link has expired."));
    }
    if (request.user.empty()) {
        return shared_file(request, parts, base);
    }
    if (parts.size() == 3 && parts[1] == "server" && parts[2] == "runs" && request.user == owner_user()) {
        std::size_t active = owner_->runner.active();
        std::lock_guard<std::mutex> lock(mutex_);
        for (const auto &[user, context] : users_) {
            active += context->runner.active();
        }
        return ok_response({{"active", active}});
    }
    ApiContext *context = this->context(request.user);
    if (!context) {
        return error_response(503, "unavailable", "Your data cannot be opened right now.");
    }
    bool account_route = parts.size() >= 3 && parts[1] == "harmony" && parts[2] == "account";
    if (!context->owner && accounts_->is_blocked(request.user) && !account_route &&
        !(parts.size() == 2 && parts[1] == "me") && !(parts.size() == 3 && parts[2] == "bootstrap")) {
        return error_response(403, "blocked", "This account is blocked. You can still export your data.");
    }
    if (std::string reason = context->owner ? "" : refusal(*context, request, parts); !reason.empty()) {
        return error_response(403, "forbidden", reason);
    }
    if (parts.size() == 4 && account_route && parts[3] == "export" &&
        (request.method == "GET" || request.method == "POST")) {
        return ok_response(request.method == "POST" ? exports_->start(*context, base)
                                                    : exports_->describe(context->user, base));
    }
    if (parts.size() == 3 && account_route && request.method == "DELETE") {
        return delete_account(*context);
    }
    if (auto response = handle_developer_routes(*accounts_, *context, request, parts)) {
        if (request.method != "GET" && response->status < 300) {
            publish_account_changes();
        }
        return *response;
    }
    if (auto response = handle_account_admin_routes(*accounts_, *context, request, parts)) {
        if (parts[1] == "admin" && request.method != "GET" && response->status < 300) {
            publish_account_changes();
        }
        return *response;
    }
    return serve(*context, request, parts, base);
}

HttpResponse Api::shared_file(const HttpRequest &request, const std::vector<std::string> &parts,
                              const std::string &base) {
    for (ApiContext *context : contexts()) {
        if (context->file(parts.size() == 3 ? parts[2] : "", false)) {
            if (auto response = handle_file_routes(*context, request, parts, base)) {
                return *response;
            }
        }
    }
    return error_response(404, "not_found", "No such file.");
}

HttpResponse Api::serve(ApiContext &context, const HttpRequest &request,
                        const std::vector<std::string> &parts, const std::string &base) {
    try {
        if (auto response = handle_workspace_routes(context, request, parts, base)) {
            return *response;
        }
        if (auto response = handle_account_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_memory_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_file_routes(context, request, parts, base)) {
            return *response;
        }
        if (auto response = handle_icon_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_artifact_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_tunnel_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_work_folder_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_crash_routes(context, request, parts)) {
            return *response;
        }
        if (auto response = handle_import_routes(context, request, parts)) {
            return *response;
        }
    } catch (const std::exception &error) {
        return error_response(400, "bad_request", error.what());
    }
    return error_response(404, "not_found", "No route for " + request.method + " " + request.path);
}

WebSocketHandlers Api::sockets() {
    WebSocketHandlers handlers;
    handlers.closed = [this](const std::shared_ptr<WebSocketPeer> &peer) {
        if (ApiContext *context = this->context(peer->user)) {
            context->hub.closed(peer);
        }
    };
    handlers.message = [this](const std::shared_ptr<WebSocketPeer> &peer, const std::string &text) {
        json message = json::parse(text, nullptr, false);
        ApiContext *context = this->context(peer->user);
        if (!message.is_object() || !context) {
            return;
        }
        std::string type = json_text(message, "type");
        std::string request_id = json_text(message, "requestId");
        json payload = message.value("payload", json::object());
        if (type == "subscribe.conversation_list") {
            context->hub.subscribe(peer, list_topic(json_text(payload, "workspaceId")));
        } else if (type == "subscribe.conversation_messages") {
            std::string conversation = json_text(payload, "conversationId");
            context->hub.subscribe(peer, messages_topic(conversation));
            if (std::optional<json> snapshot = context->runner.snapshot(conversation)) {
                peer->send_text(json{{"type", "realtime.event"},
                                     {"topic", messages_topic(conversation)},
                                     {"event", "stream_snapshot"},
                                     {"data", *snapshot}}
                                    .dump(-1, ' ', false, json::error_handler_t::replace));
            }
        } else if (type == "subscribe.user_events") {
            context->hub.subscribe(peer, user_topic());
        } else if (type == "unsubscribe") {
            context->hub.unsubscribe(peer, json_text(payload, "topic"));
        } else if (type == "chat.start") {
            context->runner.start("chat", payload, peer, request_id);
        } else if (type == "edit.start") {
            context->runner.start("edit", payload, peer, request_id);
        } else if (type == "retry.start") {
            context->runner.start("retry", payload, peer, request_id);
        } else if (type == "chat.resume") {
            if (!context->runner.resume(json_text(payload, "conversationId"), peer, request_id)) {
                peer->send_text(json{{"type", "chat.event"}, {"requestId", request_id}, {"event", "done"}, {"data", json::object()}}.dump());
            }
        } else if (type == "ping") {
            peer->send_text(json{{"type", "pong"}, {"requestId", request_id}}.dump());
        }
    };
    return handlers;
}

}  // namespace harmony
