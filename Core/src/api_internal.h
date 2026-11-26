#ifndef HARMONY_API_INTERNAL_H
#define HARMONY_API_INTERNAL_H

// What the API's parts share. Internal to the API.

#include <atomic>
#include <condition_variable>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <vector>

#include "accounts.h"
#include "harmony/agent.h"
#include "harmony/api.h"
#include "harmony/http_server.h"
#include "harmony/store.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {

using nlohmann::json;

// --- Envelope and DTOs (api_json.cpp) ------------------------------------------------

HttpResponse ok_response(const json &data);
HttpResponse error_response(int status, const std::string &code, const std::string &message);
// A JSON body, or an empty object when there is none or it does not parse.
json body_json(const HttpRequest &request);
std::string json_text(const json &value, const std::string &name);

struct ModelRoute {
    std::string provider;
    std::string model;
    bool empty() const { return model.empty(); }
};

json route_json(const ModelRoute &route);
ModelRoute route_from_json(const json &value);
Kten route_kten(const ModelRoute &route);
ModelRoute route_from_kten(const std::optional<Kten> &value);

json project_json(const Project &project, const ModelRoute &route);
json page_json(const WorkspacePage &page);
json conversation_json(const Conversation &conversation, bool generating);
json attachment_json(const Attachment &attachment, const std::string &conversation,
                     const std::string &message, const std::string &base_url);

// A conversation's path as the client shows it: each person's message, and each
// reply -- every assistant and tool message after it -- folded into one.
json display_messages(const std::vector<StoredMessage> &path, const std::string &conversation,
                      const std::string &base_url);
// The reply after `user_message` so far, as {content, thinking, parts}.
json reply_so_far(const std::vector<StoredMessage> &path, const std::string &user_message);
// The groups of sibling versions of the person's messages.
json version_groups(const std::vector<StoredMessage> &messages);

// --- Live updates (realtime.cpp) -------------------------------------------------------

class Hub {
public:
    void closed(const std::shared_ptr<WebSocketPeer> &peer);
    void subscribe(const std::shared_ptr<WebSocketPeer> &peer, const std::string &topic);
    void unsubscribe(const std::shared_ptr<WebSocketPeer> &peer, const std::string &topic);
    void publish(const std::string &topic, const std::string &event, const json &data);

private:
    std::mutex mutex_;
    std::map<std::string, std::vector<std::weak_ptr<WebSocketPeer>>> topics_;
};

std::string list_topic(const std::string &workspace);
std::string messages_topic(const std::string &conversation);
inline const char *user_topic() { return "user_events"; }

// --- Models (model_catalog.cpp) ----------------------------------------------------------

class ModelCatalog {
public:
    explicit ModelCatalog(const Gateway &gateway) : gateway_(gateway) {}
    json providers();

private:
    const Gateway &gateway_;
    std::mutex mutex_;
    json cached_;
    std::int64_t fetched_at_ = 0;
};

// --- Turns (chat_runner.cpp) -------------------------------------------------------------

// A reply being written. `content`, `thinking` and `parts` hold only what
// streamed since the last stored step; `seq` counts every event sent about it,
// so a watcher that misses one can tell and ask for a snapshot.
struct Run {
    std::string conversation;
    std::string stream_id;
    std::string user_message;
    long long seq = 0;
    std::atomic<bool> cancel{false};
    std::mutex mutex;
    std::condition_variable wake;
    bool done = false;
    // The client driving the run. A reconnecting client takes it over.
    std::shared_ptr<WebSocketPeer> peer;
    std::string type;
    std::string request_id;
    std::string content;
    std::string thinking;
    json parts = json::array();
};

class ChatRunner {
public:
    explicit ChatRunner(ApiContext &context) : context_(context) {}
    // `kind` is "chat", "edit", or "retry".
    void start(const std::string &kind, const json &payload,
               const std::shared_ptr<WebSocketPeer> &peer, const std::string &request_id);
    bool stop(const std::string &conversation);
    // Hands a live run's events to a client that reconnected, starting with a snapshot.
    bool resume(const std::string &conversation, const std::shared_ptr<WebSocketPeer> &peer,
                const std::string &request_id);
    bool running(const std::string &conversation);
    std::size_t active();
    std::optional<json> snapshot(const std::string &conversation);
    // How full the conversation's context is: the provider's token count for
    // the last model call, the history compaction weighs, and when it folds.
    json context_usage(const std::string &conversation);

private:
    friend struct TurnWork;
    ApiContext &context_;
    std::mutex mutex_;
    std::map<std::string, std::shared_ptr<Run>> runs_;
    std::map<std::string, Session> sessions_;
};

// --- Memory (memory.cpp) ---------------------------------------------------------------------

class MemoryMiner {
public:
    explicit MemoryMiner(ApiContext &context) : context_(context) {}
    // Saves what one exchange adds to memory, in the background.
    void mine_async(const std::string &conversation, const std::string &exchange);
    json regenerate(const std::string &model);
    bool start_backfill(std::string &reason);
    void stop_backfill() { stop_ = true; }
    // Folds a saved fact into the profile, batching bursts into one merge.
    void remember(const std::string &fact);
    // Applies a correction or removal to the profile, in the background.
    void revise(const std::string &instruction);
    // Adds new detail to a memory page, creating it when there is none.
    bool update_page(const std::string &id, const std::string &title, const std::string &summary,
                     const std::string &details, const ModelRoute &route);

private:
    int mine(const std::string &conversation, const std::string &exchange, const ModelRoute &route);
    void write_document(const std::string &document, const std::string &detail);
    // Runs the librarian with tools to read and update memory pages, so a
    // change to the profile keeps the pages that cover it current. Returns the
    // full updated profile the model ends on, or empty on failure.
    std::string edit_profile(const std::string &task, const std::string &prompt,
                             const ModelRoute &route);
    ApiContext &context_;
    std::atomic<bool> running_{false};
    std::atomic<bool> stop_{false};
    std::mutex pending_mutex_;
    std::vector<std::string> pending_facts_;
    bool merge_scheduled_ = false;
    std::mutex merge_mutex_;
};

// --- The context ---------------------------------------------------------------------------

// One user's view of the API: their store and live updates, their runs and
// memory work. Only the owner's turns get this machine's tools.
struct ApiContext {
    ApiContext(Store &store_ref, const Gateway &gateway_ref, const std::vector<AgentDef> &agents_ref,
               const AuthKeys &keys_ref, ModelCatalog &catalog_ref, Accounts &accounts_ref,
               std::string user_id)
        : store(store_ref), gateway(gateway_ref), agents(agents_ref), keys(keys_ref),
          catalog(catalog_ref), accounts(accounts_ref), user(std::move(user_id)),
          owner(user == owner_user()), runner(*this), miner(*this) {}

    Store &store;
    const Gateway &gateway;
    const std::vector<AgentDef> &agents;
    AuthKeys keys;
    Hub hub;
    ModelCatalog &catalog;
    Accounts &accounts;
    const std::string user;
    const bool owner;
    ChatRunner runner;
    MemoryMiner miner;

    bool entitled(const std::string &name) const { return accounts.entitled(user, name); }

    // The route a setting names for a workspace ("chat", "title", "memory",
    // "fallback"), or an empty route.
    ModelRoute workspace_route(const std::string &kind, const std::string &workspace) const;
    // The route to use when nothing more specific is chosen.
    ModelRoute default_route(const std::string &workspace) const;
    // The thinking level new chats start with.
    std::string home_reasoning() const;
    // Saves the model and thinking level new chats start with, in every
    // workspace, and tells every device.
    void set_home(const ModelRoute &route, const std::string &reasoning);
    // One answer from a model, for titles and background documents, with no
    // output cap. Background work thinks hard by default; titles pass
    // "instant". Empty on failure.
    std::string ask(const ModelRoute &route, const std::string &system, const std::string &prompt,
                    const std::string &reasoning = "high") const;
    // Like `ask`, but the model may call the given tools: each round its calls
    // run through `run`, and the loop ends when it answers with plain text,
    // which is returned. For background work that needs to fetch and change
    // things, such as the memory librarian keeping pages current.
    std::string ask_tools(const ModelRoute &route, const std::string &system,
                          const std::string &prompt, const std::vector<ToolDef> &tools,
                          const std::function<ToolResult(const ToolCall &)> &run,
                          const std::string &reasoning = "high") const;
    // Fills a request's provider/model, honouring entitlements and falling back
    // to the account's background or default model when a route is not allowed.
    void resolve_model(std::string &provider, std::string &model) const;
    // The owner's GPT 6.1 Sol selection belongs to their ChatGPT subscription.
    void prefer_owner_subscription(std::string &provider, std::string &model) const;
    // The accepted memories and preferences, as a system message for a turn.
    std::vector<Message> preamble(const std::string &workspace, const ModelRoute &route) const;
    // A file the person uploaded, with its bytes as base64 when `with_data`.
    std::optional<Attachment> file(const std::string &id, bool with_data) const;
};

// Route handlers. Each answers nullopt when the path is not its own.
std::optional<HttpResponse> handle_workspace_routes(ApiContext &context, const HttpRequest &request,
                                                    const std::vector<std::string> &parts,
                                                    const std::string &base_url);
std::optional<HttpResponse> handle_account_routes(ApiContext &context, const HttpRequest &request,
                                                  const std::vector<std::string> &parts);
std::optional<HttpResponse> handle_memory_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts);
// Bytes of every file the store keeps.
std::int64_t stored_bytes(const Store &store);

std::optional<HttpResponse> handle_file_routes(ApiContext &context, const HttpRequest &request,
                                               const std::vector<std::string> &parts,
                                               const std::string &base_url);

std::optional<HttpResponse> handle_artifact_routes(ApiContext &context, const HttpRequest &request,
                                                   const std::vector<std::string> &parts);

std::optional<HttpResponse> handle_tunnel_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts);

// Keeps the crash reports the apps send (api_crashes.cpp).
std::optional<HttpResponse> handle_crash_routes(ApiContext &context, const HttpRequest &request,
                                                const std::vector<std::string> &parts);
// Brings in a ChatGPT data export from a path on this machine (api_import.cpp).
std::optional<HttpResponse> handle_import_routes(ApiContext &context, const HttpRequest &request,
                                                 const std::vector<std::string> &parts);
std::optional<HttpResponse> handle_work_folder_routes(ApiContext &context, const HttpRequest &request,
                                                      const std::vector<std::string> &parts);
// The person's own account at /harmony/account, and the owner's view of every
// account, tier and promo under /admin.
// The person's plan, usage and storage, as /harmony/account returns it.
json account_json(Accounts &accounts, ApiContext &context);

// Zips of each person's data (api_export.cpp), downloadable for a day. The
// registry is the owner's store; the zips live in `directory`.
class Exports {
public:
    Exports(Store &registry, std::string directory);
    // Starts preparing the person's export unless one is on its way.
    json start(ApiContext &context, const std::string &base);
    // {status: none, preparing, ready or failed; url, expiresAt, sizeBytes}.
    json describe(const std::string &user, const std::string &base) const;
    // The zip a link names, while it is valid.
    std::optional<HttpResponse> download(const std::string &token);
    void forget(const std::string &user);
    // Deletes the zips whose day is over.
    void prune();

private:
    void build(ApiContext &context, const std::string &user, const std::string &token, const std::string &base);
    void remove_files(const std::string &user);

    Store &registry_;
    std::string directory_;
    std::mutex mutex_;
};
// The owner's developer page under /harmony/developer.
std::optional<HttpResponse> handle_developer_routes(Accounts &accounts, ApiContext &context,
                                                    const HttpRequest &request,
                                                    const std::vector<std::string> &parts);
std::optional<HttpResponse> handle_account_admin_routes(Accounts &accounts, ApiContext &context,
                                                        const HttpRequest &request,
                                                        const std::vector<std::string> &parts);
std::optional<HttpResponse> handle_icon_routes(ApiContext &context, const HttpRequest &request,
                                               const std::vector<std::string> &parts);
// A vendor group's icon URLs, {"light", "dark"}, or null when it has none.
json group_icon_json(const std::string &group);

// The folder a Work chat runs in, or empty.
std::string work_folder(const Store &store, const std::string &conversation);

// The computer Work's tools run on, or empty for this server, and its name.
std::string work_device(const Store &store);
std::string work_device_name(const Store &store);

// The memory tools: remember, revise_memory, search_memories, and memory
// pages. Work turns, whose prompt leaves the profile out, also get read_memory.
TurnTools with_memory_tools(ApiContext &context, TurnTools tools, const std::string &conversation,
                            bool work);
// The route background memory work runs on.
ModelRoute memory_route(ApiContext &context);
// The system prompt for rewriting the profile document, given the task.
std::string memory_document_system(const std::string &task);
// How the model should use memory, with the index of memory pages.
std::string memory_instructions(const Store &store);
std::string memory_pages_index(const Store &store);
// Appends one entry to the memory edit history a person can review. `kind` is
// "profile" or "page"; `title` names the page (empty for the profile); `detail`
// is a short line on what changed.
void record_memory_history(Store &store, const std::string &kind, const std::string &title,
                           const std::string &detail);

// The create_artifact and update_artifact tools, for one conversation's turns.
TurnTools artifact_tools(ApiContext &context, const std::string &workspace,
                         const std::string &conversation);

// The system prompt for Work, adapted from the Codex prompt for GPT-6.
std::string work_instructions();
// How Harmony talks in chat, for every model.
std::string chat_persona();
std::string chat_research_guidance();

// A user message as the model sees it: image bytes loaded, small text files
// placed in the turn, and larger or binary files named by their
// attachments/<id> path.
Message with_attachment_contents(const ApiContext &context, Message message);
// Adds read_attachment, which reads or searches an attached text file.
TurnTools with_attachment_tools(ApiContext &context, TurnTools tools);

// Adds web_search and web_fetch, backed by Parallel, when PARALLEL_API_KEY
// is set.
TurnTools with_web_tools(TurnTools tools, const std::string &model);

// A file record, naming the message that carried it.
Kten with_file_message(const Kten &record, const std::string &message);

std::string base_url_of(const std::string &host);

// The setting that keeps a conversation's last model call's token use.
inline std::string context_setting(const std::string &conversation) {
    return "context." + conversation;
}

}  // namespace harmony

#endif
