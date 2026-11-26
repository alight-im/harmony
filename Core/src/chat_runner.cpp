#include <algorithm>
#include <cctype>
#include <chrono>
#include <cstdio>
#include <thread>

#include "api_internal.h"
#include "harmony/compaction.h"
#include "harmony/model_roles.h"
#include "harmony/reasoning_transfer.h"
#include "harmony/project_context.h"
#include "harmony/tunnel.h"

namespace harmony {
namespace {

std::string title_from(const std::string &text) {
    std::string title = text.substr(0, text.find('\n'));
    if (title.size() > 60) {
        title = title.substr(0, 60);
        while (!title.empty() && (static_cast<unsigned char>(title.back()) & 0xC0) == 0x80) {
            title.pop_back();
        }
        if (!title.empty() && (static_cast<unsigned char>(title.back()) & 0x80) != 0) {
            title.pop_back();
        }
        title += "...";
    }
    return title.empty() ? "New chat" : title;
}

std::string dump(const json &value) {
    return value.dump(-1, ' ', false, json::error_handler_t::replace);
}

void send_event(const std::shared_ptr<WebSocketPeer> &peer, const std::string &type,
                const std::string &request_id, const std::string &event, const json &data) {
    peer->send_text(dump({{"type", type}, {"requestId", request_id}, {"event", event}, {"data", data}}));
}

// Sends to whichever client drives the run now.
void send_run(Run &run, const std::string &event, const json &data) {
    std::lock_guard<std::mutex> lock(run.mutex);
    send_event(run.peer, run.type, run.request_id, event, data);
}

std::string reasoning_level(const std::string &variant) {
    if (variant == "instant" || variant == "minimal" || variant == "low" || variant == "medium" || variant == "high" ||
        variant == "xhigh" || variant == "max") {
        return variant;
    }
    return "";
}

std::string clean_title(std::string title) {
    title = title.substr(0, title.find('\n'));
    std::size_t start = title.find_first_not_of(" \t\"'*#");
    std::size_t end = title.find_last_not_of(" \t\"'*.");
    title = start == std::string::npos ? "" : title.substr(start, end - start + 1);
    if (title.size() > 80) {
        title = title_from(title);
    }
    return title;
}

// OpenRouter's free router sometimes lands on a moderation model, which
// answers with a verdict ("User Safety: safe") instead of a title.
bool looks_like_verdict(const std::string &title) {
    std::string lowered = title;
    std::transform(lowered.begin(), lowered.end(), lowered.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return lowered.find("safety") != std::string::npos || lowered == "safe" || lowered == "unsafe" ||
           lowered.rfind("safe", 0) == 0 || lowered.find(": safe") != std::string::npos ||
           lowered.find(": unsafe") != std::string::npos;
}

std::string generate_title(const ApiContext &context, const ModelRoute &route,
                           const std::string &user_text, const std::string &reply) {
    for (int attempt = 0; attempt < 3; ++attempt) {
        std::string title = clean_title(context.ask(
            route,
            "Write a short title, at most six words, for the conversation below. Answer with "
            "the title only.",
            "User: " + user_text.substr(0, 2000) + "\n\nAssistant: " + reply.substr(0, 2000), "instant"));
        if (!title.empty() && !looks_like_verdict(title)) {
            return title;
        }
    }
    return title_from(user_text);
}

std::string reply_text(const std::vector<StoredMessage> &path, const std::string &after) {
    std::string text;
    bool seen = false;
    for (const StoredMessage &stored : path) {
        if (stored.id == after) {
            seen = true;
            continue;
        }
        if (!seen || stored.message.role != Role::Assistant) {
            continue;
        }
        for (const Output &output : stored.message.outputs) {
            if (output.kind == Output::Kind::Text) {
                text += output.text;
            }
        }
    }
    return text;
}

// Everything written of the reply so far: its stored steps, then what streamed
// since. Call with the run's mutex held.
json run_state(const Store &store, const Run &run) {
    json state = reply_so_far(store.active_path(run.conversation), run.user_message);
    if (!run.content.empty()) {
        std::string content = state["content"].get<std::string>();
        state["content"] = content.empty() ? run.content : content + "\n\n" + run.content;
        state["parts"].push_back({{"type", "text"}, {"text", run.content}});
    }
    state["thinking"] = state["thinking"].get<std::string>() + run.thinking;
    for (const json &part : run.parts) {
        state["parts"].push_back(part);
    }
    state["streamId"] = run.stream_id;
    state["seq"] = run.seq;
    return state;
}

// A turn's output, to the client that asked for it and to anyone watching the
// conversation.
using Clock = std::chrono::steady_clock;

long long ms_since(Clock::time_point from) {
    return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - from).count();
}

// Where a turn's time went, for the owner's log: each mark is milliseconds
// since the message arrived, -1 when it never happened.
struct TurnTiming {
    Clock::time_point received = Clock::now();
    long long started = -1;
    long long prepared = -1;
    long long first_thinking = -1;
    long long first_text = -1;
    std::string calls;
    Usage usage;
    // The turn's final model call: its prompt is what the conversation fills
    // of the context window now.
    Usage last;

    void mark(long long &at) {
        if (at < 0) {
            at = ms_since(received);
        }
    }

    void log(const std::string &conversation, const ModelRoute &route, const std::string &reasoning,
             TurnEnd end) const {
        const char *ended = end == TurnEnd::Finished ? "finished" : end == TurnEnd::Cancelled ? "cancelled" : "failed";
        std::fprintf(stderr,
                     "harmony-core: turn %s %s/%s reasoning=%s started=%lldms prepared=%lldms "
                     "first_thinking=%lldms first_text=%lldms done=%lldms calls=[%s] in=%lld cached=%lld "
                     "written=%lld out=%lld %s\n",
                     conversation.c_str(), route.provider.c_str(), route.model.c_str(),
                     reasoning.empty() ? "-" : reasoning.c_str(), started, prepared, first_thinking, first_text,
                     ms_since(received), calls.c_str(), usage.input, usage.cache_read, usage.cache_write,
                     usage.output, ended);
    }
};

class RunSink : public TurnSink {
public:
    RunSink(ApiContext &context, std::shared_ptr<Run> run, ModelRoute route, TurnTiming &timing)
        : context_(context), run_(std::move(run)), route_(std::move(route)),
          topic_(messages_topic(run_->conversation)), timing_(timing) {}

    void used(const Usage &usage) override {
        context_.accounts.charge(context_.user, route_.provider, route_.model, usage);
        timing_.calls += (timing_.calls.empty() ? "" : ",") + std::to_string(ms_since(timing_.received));
        timing_.usage.input += usage.input;
        timing_.usage.output += usage.output;
        timing_.usage.cache_read += usage.cache_read;
        timing_.usage.cache_write += usage.cache_write;
        if (!usage.empty()) {
            timing_.last = usage;
        }
    }

    void text(const std::string &piece) override {
        timing_.mark(timing_.first_text);
        long long seq;
        {
            std::lock_guard<std::mutex> lock(run_->mutex);
            run_->content += piece;
            seq = ++run_->seq;
        }
        send("delta", {{"streamId", run_->stream_id}, {"content", piece}, {"seq", seq}});
        context_.hub.publish(topic_, "stream_token",
                             {{"streamId", run_->stream_id}, {"content", piece}, {"seq", seq}});
    }

    void reasoning(const std::string &piece) override {
        timing_.mark(timing_.first_thinking);
        long long seq;
        {
            std::lock_guard<std::mutex> lock(run_->mutex);
            run_->thinking += piece;
            seq = ++run_->seq;
        }
        send("thinking", {{"streamId", run_->stream_id}, {"thinking", piece}, {"seq", seq}});
        context_.hub.publish(topic_, "stream_thinking",
                             {{"streamId", run_->stream_id}, {"content", piece}, {"seq", seq}});
    }

    // The streamed step is in the store now, so the tail starts over. Watchers
    // get the whole reply again, which also mends anything they missed.
    void saved() override {
        json state;
        {
            std::lock_guard<std::mutex> lock(run_->mutex);
            run_->content.clear();
            run_->thinking.clear();
            run_->parts = json::array();
            ++run_->seq;
            state = run_state(context_.store, *run_);
        }
        context_.hub.publish(topic_, "stream_snapshot", state);
    }

    void tool_started(const ToolCall &call, const std::string &, const std::string &,
                      const std::string &) override {
        json input = json::parse(call.input, nullptr, false);
        if (input.is_discarded()) {
            input = call.input;
        }
        json data = {{"streamId", run_->stream_id}, {"toolName", call.name}, {"input", input}};
        {
            std::lock_guard<std::mutex> lock(run_->mutex);
            run_->parts.push_back(
                {{"type", "tool"}, {"toolName", call.name}, {"callId", call.id}, {"input", input}});
            data["seq"] = ++run_->seq;
        }
        send("tool_call", data);
        context_.hub.publish(topic_, "stream_tool_call", data);
    }

    void tool_finished(const ToolCall &call, const ToolResult &result, const std::string &,
                       const std::string &, const std::string &) override {
        json output = result.failed ? json(result.error) : json(result.output);
        json data = {{"streamId", run_->stream_id}, {"toolName", call.name}, {"output", output}};
        if (result.failed) {
            data["error"] = output;
        }
        {
            std::lock_guard<std::mutex> lock(run_->mutex);
            for (json &part : run_->parts) {
                if (part.value("callId", "") == call.id && !part.contains("output")) {
                    part[result.failed ? "error" : "output"] = output;
                    break;
                }
            }
            data["seq"] = ++run_->seq;
        }
        send("tool_result", data);
        context_.hub.publish(topic_, "stream_tool_result", data);
    }

    bool cancelled() override { return run_->cancel; }

    void send(const std::string &event, const json &data) { send_run(*run_, event, data); }

private:
    ApiContext &context_;
    std::shared_ptr<Run> run_;
    ModelRoute route_;
    std::string topic_;
    TurnTiming &timing_;
};

}  // namespace

// One turn's work, off the socket's thread.
// Quiet stretches (a slow tool, a long think) still show the run is alive, so
// clients don't take the silence for a dead connection.
void beat(ApiContext &context, Run &run) {
    std::string topic = messages_topic(run.conversation);
    json data = {{"streamId", run.stream_id}};
    std::unique_lock<std::mutex> lock(run.mutex);
    while (!run.wake.wait_for(lock, std::chrono::seconds(5), [&] { return run.done; })) {
        send_event(run.peer, run.type, run.request_id, "heartbeat", data);
        lock.unlock();
        context.hub.publish(topic, "stream_heartbeat", data);
        lock.lock();
    }
}

struct TurnWork {
    ChatRunner &runner;
    std::shared_ptr<Run> run;
    std::shared_ptr<WebSocketPeer> peer;
    std::string type;
    std::string request_id;
    std::string project;
    ModelRoute route;
    std::string reasoning;
    std::string user_id;
    std::vector<StoredMessage> path;
    bool first_exchange = false;
    ModelRoute title_route;
    TurnTiming timing;

    Session session() {
        ApiContext &context = runner.context_;
        std::lock_guard<std::mutex> lock(runner.mutex_);
        auto cached = runner.sessions_.find(run->conversation);
        std::string parent = path.size() >= 2 ? path[path.size() - 2].id : "";
        if (cached != runner.sessions_.end() && !parent.empty() && cached->second.leaf == parent &&
            cached->second.provider == route.provider && cached->second.model == route.model) {
            Session reused = cached->second;
            reused.history.push_back(with_attachment_contents(context, path.back().message));
            reused.leaf = user_id;
            return reused;
        }
        Session built;
        built.stored = run->conversation;
        built.leaf = user_id;
        built.provider = route.provider;
        built.model = route.model;
        for (const StoredMessage &stored : path) {
            if (stored.status != MessageStatus::Failed && stored.message.role != Role::System) {
                Message message = reasoning_for_model(stored.message, stored.model, route.provider, route.model);
                if (message.role != Role::Assistant || !message.outputs.empty() || stored.message.outputs.empty()) {
                    built.history.push_back(with_attachment_contents(context, std::move(message)));
                }
            }
        }
        return built;
    }

    void operator()() {
        ApiContext &context = runner.context_;
        timing.mark(timing.started);
        Session turn_session = session();
        RunSink sink(context, run, route, timing);
        std::thread heartbeat([live = run, &context] { beat(context, *live); });
        TurnModel model{route.provider, route.model, reasoning};
        std::tie(model.compactor_provider, model.compactor_model) =
            context.accounts.background_model_for(context.user);
        TurnTools artifacts = context.entitled(entitlement::artifacts)
                                  ? artifact_tools(context, project, run->conversation)
                                  : TurnTools{};
        bool work = is_work_project(context.store, project);
        if (context.entitled(entitlement::memory)) {
            artifacts = with_memory_tools(context, std::move(artifacts), run->conversation, work);
        }
        if (context.entitled(entitlement::files)) {
            artifacts = with_attachment_tools(context, std::move(artifacts));
        }
        if (context.entitled(entitlement::web)) {
            artifacts = with_web_tools(std::move(artifacts), route.model);
        }
        artifacts.host = work && context.entitled(entitlement::host);
        std::string folder = work ? work_folder(context.store, run->conversation) : "";
        TunnelRoute tunnel(work ? work_device(context.store) : "", folder);
        ProjectScope scope(work ? run->conversation : "", folder);
        std::vector<Message> preamble = context.preamble(project, route);
        if (!folder.empty() && !preamble.empty()) {
            preamble.front().content += "\n\nThis chat works in the folder " + folder +
                                        ". Commands start there and relative paths are read from it." +
                                        project_preamble(folder);
        }
        timing.mark(timing.prepared);
        TurnOutcome outcome = run_agent(context.gateway, turn_session, model, context.agents, sink,
                                        &context.store, preamble, &artifacts);
        if (context.owner) {
            timing.log(run->conversation, route, reasoning, outcome.end);
        }
        {
            std::lock_guard<std::mutex> lock(run->mutex);
            run->done = true;
        }
        run->wake.notify_all();
        heartbeat.join();
        {
            std::lock_guard<std::mutex> lock(runner.mutex_);
            if (outcome.end == TurnEnd::Failed) {
                runner.sessions_.erase(run->conversation);
            } else {
                runner.sessions_[run->conversation] = turn_session;
            }
            runner.runs_.erase(run->conversation);
        }
        if (!timing.last.empty()) {
            const Usage &last = timing.last;
            context.store.set_setting(
                context_setting(run->conversation),
                Kten::object("ContextUsage")
                    .set("prompt", static_cast<std::int64_t>(last.input + last.cache_read + last.cache_write))
                    .set("output", static_cast<std::int64_t>(last.output))
                    .set("provider", route.provider)
                    .set("model", route.model)
                    .set("at", store_now()));
        }

        std::string base = base_url_of(peer->host);
        std::vector<StoredMessage> after = context.store.active_path(run->conversation);
        json messages = display_messages(after, run->conversation, base);
        std::string reply = reply_text(after, user_id);
        json complete = {{"streamId", run->stream_id},
                         {"messageId", outcome.first_stored},
                         {"content", reply},
                         {"thinking", run->thinking},
                         {"stopped", outcome.end == TurnEnd::Cancelled}};
        if (outcome.end == TurnEnd::Failed) {
            sink.send("error", {{"streamId", run->stream_id}, {"message", outcome.error}});
        } else {
            json done_event = {{"streamId", run->stream_id},
                               {"messageId", outcome.first_stored},
                               {"content", reply},
                               {"messages", messages},
                               {"stopped", outcome.end == TurnEnd::Cancelled}};
            if (!outcome.actual_model.empty()) {
                done_event["actualModel"] = outcome.actual_model;
            }
            sink.send("done", done_event);
        }
        context.hub.publish(messages_topic(run->conversation), "stream_complete", complete);

        std::optional<Conversation> conversation = context.store.conversation(run->conversation);
        if (!conversation) {
            return;
        }
        conversation->last_reply_at = store_now();
        // The provider fell back to another model: make it the conversation's
        // model so every device follows, as Anthropic advises.
        bool switched = !outcome.actual_model.empty() && outcome.actual_model != conversation->model;
        if (switched) {
            conversation->model = outcome.actual_model;
        }
        context.store.update_conversation(*conversation);
        json conversation_update = {{"id", conversation->id},
                                    {"runStatus", "idle"},
                                    {"lastReplyAt", conversation->last_reply_at}};
        if (switched) {
            conversation_update["modelRoute"] = route_json({conversation->provider, conversation->model});
        }
        context.hub.publish(list_topic(project), "conversation_updated", conversation_update);

        std::string user_text = path.empty() ? "" : path.back().message.content;
        if (first_exchange && outcome.end != TurnEnd::Failed) {
            std::string title = generate_title(context, title_route, user_text, reply);
            if (!title.empty()) {
                if (std::optional<Conversation> latest = context.store.conversation(run->conversation)) {
                    latest->title = title;
                    context.store.update_conversation(*latest);
                    context.hub.publish(list_topic(project), "conversation_updated",
                                        conversation_json(*latest, false));
                }
            }
        }
        if (outcome.end == TurnEnd::Finished && !reply.empty() && context.entitled(entitlement::memory)) {
            context.miner.mine_async(run->conversation,
                                     "User: " + user_text + "\n\nAssistant: " + reply);
        }
    }
};

bool ChatRunner::resume(const std::string &conversation, const std::shared_ptr<WebSocketPeer> &peer,
                        const std::string &request_id) {
    std::shared_ptr<Run> run;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        auto found = runs_.find(conversation);
        if (found == runs_.end()) {
            return false;
        }
        run = found->second;
    }
    std::lock_guard<std::mutex> lock(run->mutex);
    run->peer = peer;
    run->request_id = request_id;
    send_event(peer, run->type, request_id, "snapshot", run_state(context_.store, *run));
    return true;
}

bool ChatRunner::stop(const std::string &conversation) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = runs_.find(conversation);
    if (found == runs_.end()) {
        return false;
    }
    found->second->cancel = true;
    return true;
}

bool ChatRunner::running(const std::string &conversation) {
    std::lock_guard<std::mutex> lock(mutex_);
    return runs_.count(conversation) > 0;
}

std::size_t ChatRunner::active() {
    std::lock_guard<std::mutex> lock(mutex_);
    return runs_.size();
}

std::optional<json> ChatRunner::snapshot(const std::string &conversation) {
    std::shared_ptr<Run> run;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        auto found = runs_.find(conversation);
        if (found == runs_.end()) {
            return std::nullopt;
        }
        run = found->second;
    }
    std::lock_guard<std::mutex> lock(run->mutex);
    return run_state(context_.store, *run);
}

json ChatRunner::context_usage(const std::string &conversation) {
    std::vector<Message> history;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (auto cached = sessions_.find(conversation); cached != sessions_.end()) {
            history = cached->second.history;
        }
    }
    if (history.empty()) {
        // What the next turn would build when nothing is cached.
        for (const StoredMessage &stored : context_.store.active_path(conversation)) {
            if (stored.status != MessageStatus::Failed && stored.message.role != Role::System) {
                history.push_back(with_attachment_contents(context_, stored.message));
            }
        }
    }
    bool compacted = history_compacted(history);
    auto [compactor_provider, compactor_model] = context_.accounts.background_model_for(context_.user);
    TurnModel compactor = compaction_model(context_.gateway, compactor_provider, compactor_model);

    json last = nullptr;
    if (std::optional<Kten> saved = context_.store.setting(context_setting(conversation))) {
        last = {{"promptTokens", saved->int_or("prompt")},
                {"outputTokens", saved->int_or("output")},
                {"modelRoute", route_json({saved->text_or("provider"), saved->text_or("model")})},
                {"at", saved->int_or("at")}};
    }
    return {{"lastRequest", last},
            {"history",
             {{"estimatedTokens", history_chars(history) / compaction_chars_per_token},
              {"messages", history.size()},
              {"compacted", compacted}}},
            {"compaction",
             {{"atTokens", compaction_token_budget},
              {"keepRecent", compaction_keep_recent},
              {"charsPerToken", compaction_chars_per_token},
              {"model", compactor.model}}}};
}

void ChatRunner::start(const std::string &kind, const json &payload,
                       const std::shared_ptr<WebSocketPeer> &peer, const std::string &request_id) {
    TurnTiming timing;
    std::string type = kind + ".event";
    auto fail = [&](const std::string &message) {
        send_event(peer, type, request_id, "error", {{"message", message}});
    };
    Store &store = context_.store;
    std::string id = json_text(payload, "conversationId");
    std::optional<Conversation> conversation = store.conversation(id);
    if (!conversation) {
        fail("That conversation does not exist.");
        return;
    }
    if (std::string reason = context_.accounts.blocked(context_.user); !reason.empty()) {
        fail(reason);
        return;
    }
    if (is_work_project(store, conversation->project) && !context_.entitled(entitlement::work)) {
        fail("Your plan does not include Work.");
        return;
    }

    auto run = std::make_shared<Run>();
    run->conversation = id;
    run->stream_id = store_new_id();
    run->peer = peer;
    run->type = type;
    run->request_id = request_id;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (runs_.count(id)) {
            fail("A reply is already being written in this conversation.");
            return;
        }
        runs_[id] = run;
    }
    auto abandon = [&](const std::string &message) {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            runs_.erase(id);
        }
        fail(message);
    };

    ModelRoute route = route_from_json(payload.value("modelRoute", json()));
    std::string variant = json_text(payload, "thinkingVariant");
    if (!route.empty()) {
        context_.prefer_owner_subscription(route.provider, route.model);
    } else {
        route = {conversation->provider, conversation->model};
        context_.prefer_owner_subscription(route.provider, route.model);
    }
    if (route.empty()) {
        route = context_.default_route(conversation->project);
    }
    if (route.empty()) {
        abandon("No model is available. Add a provider key to ~/.harmony/auth.toml.");
        return;
    }
    if (!context_.entitled(context_.accounts.model_class(route.provider, route.model))) {
        abandon("Your plan doesn't include this model. Pick another one.");
        return;
    }
    if (!route_from_json(payload.value("modelRoute", json())).empty()) {
        context_.set_home(route, variant);
    }

    std::string user_id;
    bool first_exchange = false;
    std::string target = json_text(payload, "messageId");
    if (kind == "chat") {
        Message message = user_message(json_text(payload, "message"));
        if (payload.contains("attachments") && payload["attachments"].is_array()) {
            for (const json &attachment : payload["attachments"]) {
                if (std::optional<Attachment> known = context_.file(json_text(attachment, "id"), false)) {
                    message.attachments.push_back(*known);
                }
            }
        }
        if (message.content.empty() && message.attachments.empty()) {
            abandon("The message is empty.");
            return;
        }
        first_exchange = conversation->leaf.empty();
        std::optional<StoredMessage> stored = store.append_message(id, conversation->leaf, message, "");
        if (!stored) {
            abandon("The message could not be saved.");
            return;
        }
        user_id = stored->id;
        for (const Attachment &attachment : message.attachments) {
            if (std::optional<Kten> record = store.setting("file." + attachment.id)) {
                store.set_setting("file." + attachment.id, with_file_message(*record, user_id));
            }
        }
    } else if (kind == "edit") {
        std::vector<StoredMessage> original = store.path_to(id, target);
        if (original.empty() || original.back().message.role != Role::User) {
            abandon("That message cannot be edited.");
            return;
        }
        Message message = user_message(json_text(payload, "content"));
        message.attachments = original.back().message.attachments;
        if (payload.contains("attachments") && payload["attachments"].is_array()) {
            message.attachments.clear();
            for (const json &attachment : payload["attachments"]) {
                if (std::optional<Attachment> known = context_.file(json_text(attachment, "id"), false)) {
                    message.attachments.push_back(*known);
                }
            }
        }
        std::optional<StoredMessage> stored =
            store.append_message(id, original.back().parent, message, "");
        if (!stored) {
            abandon("The edit could not be saved.");
            return;
        }
        user_id = stored->id;
        first_exchange = original.back().parent.empty();
    } else {
        std::vector<StoredMessage> original = store.path_to(id, target);
        for (auto it = original.rbegin(); it != original.rend(); ++it) {
            if (it->message.role == Role::User) {
                user_id = it->id;
                break;
            }
        }
        if (user_id.empty()) {
            abandon("That reply cannot be regenerated.");
            return;
        }
    }

    if (route.provider != conversation->provider || route.model != conversation->model ||
        (!variant.empty() && variant != conversation->reasoning)) {
        if (std::optional<Conversation> latest = store.conversation(id)) {
            latest->provider = route.provider;
            latest->model = route.model;
            latest->reasoning = variant.empty() ? latest->reasoning : variant;
            store.update_conversation(*latest);
            context_.hub.publish(list_topic(conversation->project), "conversation_updated",
                                 {{"id", id},
                                  {"modelRoute", route_json(route)},
                                  {"thinkingVariant", latest->reasoning}});
        }
    }

    {
        std::lock_guard<std::mutex> lock(run->mutex);
        run->user_message = user_id;
    }
    std::vector<StoredMessage> path = store.path_to(id, user_id);
    json user_dto = display_messages({path.back()}, id, base_url_of(peer->host)).at(0);
    json opened = {{"streamId", run->stream_id}, {"message", user_dto}};
    send_event(peer, type, request_id, "user_message", opened);
    context_.hub.publish(messages_topic(id), "user_message", opened);
    context_.hub.publish(list_topic(conversation->project), "conversation_updated",
                         {{"id", id}, {"runStatus", "generating"}});

    auto [title_provider, title_model] = context_.accounts.default_model("title");
    ModelRoute title_route{title_provider, title_model};
    if (title_route.empty()) {
        title_route = route;
    }

    TurnWork work{*this,
                  run,
                  peer,
                  type,
                  request_id,
                  conversation->project,
                  route,
                  reasoning_level(variant),
                  user_id,
                  std::move(path),
                  first_exchange,
                  title_route,
                  timing};
    std::thread(std::move(work)).detach();
}

}  // namespace harmony
