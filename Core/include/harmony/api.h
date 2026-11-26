#ifndef HARMONY_API_H
#define HARMONY_API_H

// The API the Harmony client speaks: REST under `/api`, answered in a
// `{ ok, data }` envelope, and one WebSocket at `/api/realtime/ws` that carries
// chat streams and live updates. Everything it serves comes from the store.

#include <condition_variable>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <vector>

#include "harmony/auth.h"
#include "harmony/clerk.h"
#include "harmony/gateway.h"
#include "harmony/http_server.h"
#include "harmony/store.h"
#include "harmony/subagent.h"

namespace harmony {

struct ApiContext;
class ModelCatalog;
class Accounts;
class Exports;

// The user the machine's owner is known as. Only the owner's turns run tools on
// this machine, and only the owner reaches its computers and folders.
inline const std::string &owner_user() {
    static const std::string id = "owner";
    return id;
}

// Who may reach the API. A request from a web page (it carries an Origin) or
// through a name that is not this machine (DNS rebinding) is refused. With a
// token or Clerk set up, every request must say who sends it.
struct AccessPolicy {
    // Accepted as `Authorization: Bearer <token>`, as the owner.
    std::string token;
    // Checks Clerk session tokens sent the same way.
    std::shared_ptr<ClerkVerifier> clerk;
    // The Clerk user id of the owner.
    std::string owner;
    // Host names accepted besides localhost and IP literals.
    std::vector<std::string> hosts;
    // Origins accepted; any other request that names an origin is refused.
    std::vector<std::string> origins;
};

// A refusal for a request the policy does not admit, or nullopt. Sets
// `request.user` to who sent it; only a file fetch may name nobody.
std::optional<HttpResponse> refuse_request(const AccessPolicy &policy, HttpRequest &request);

// Whether `host` names only this machine.
bool loopback_host(const std::string &host);

// Each user has a store of their own, so nothing one of them does reaches
// another. The owner's is `store`; the others live under `users_directory`,
// one directory per Clerk user id.
class Api {
public:
    Api(Store &store, const Gateway &gateway, const std::vector<AgentDef> &agents,
        const AuthKeys &keys, std::string users_directory);
    ~Api();

    HttpResponse handle(const HttpRequest &request);
    WebSocketHandlers sockets();

private:
    // The user's context, opening their store the first time. Null when it
    // cannot be opened.
    ApiContext *context(const std::string &user);
    HttpResponse serve(ApiContext &context, const HttpRequest &request,
                       const std::vector<std::string> &parts, const std::string &base);
    // A file fetched by id alone, from whichever store holds it.
    HttpResponse shared_file(const HttpRequest &request, const std::vector<std::string> &parts,
                             const std::string &base);

    // Sends every open account its plan and the models it may use, after the
    // owner changes plans or the catalog changes.
    void publish_account_changes();
    HttpResponse apple_notification(const HttpRequest &request);
    // Deletes the person's account and data; blocked accounts and the owner's
    // cannot be deleted.
    HttpResponse delete_account(ApiContext &context);
    std::vector<ApiContext *> contexts();

    const Gateway &gateway_;
    const std::vector<AgentDef> &agents_;
    AuthKeys keys_;
    std::string users_directory_;
    std::unique_ptr<ModelCatalog> catalog_;
    std::unique_ptr<Accounts> accounts_;
    std::unique_ptr<ApiContext> owner_;
    std::mutex mutex_;
    std::map<std::string, std::unique_ptr<Store>> stores_;
    std::map<std::string, std::unique_ptr<ApiContext>> users_;
    // Deleted accounts' stores, kept open until exit for requests in flight.
    std::vector<std::unique_ptr<Store>> retired_stores_;
    std::vector<std::unique_ptr<ApiContext>> retired_users_;
    std::unique_ptr<Exports> exports_;
    std::condition_variable_any watch_wake_;
    std::mutex watch_mutex_;
    std::jthread catalog_watch_;
};

}  // namespace harmony

#endif
