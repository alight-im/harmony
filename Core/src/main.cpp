#include <curl/curl.h>

#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <iostream>

#include "harmony/agent.h"
#include "harmony/api.h"
#include "harmony/auth.h"
#include "harmony/gateway.h"
#include "harmony/paths.h"
#include "harmony/http_server.h"
#include "harmony/store.h"
#include "harmony/subagent.h"
#include "harmony/tunnel.h"

namespace {

std::string environment(const char *name) {
    const char *value = std::getenv(name);
    return value ? value : "";
}

std::vector<std::string> environment_list(const char *name) {
    std::vector<std::string> out;
    std::string text = environment(name);
    std::size_t start = 0;
    while (start < text.size()) {
        std::size_t comma = text.find(',', start);
        std::string item = text.substr(start, comma == std::string::npos ? std::string::npos : comma - start);
        item.erase(0, item.find_first_not_of(' '));
        item.erase(item.find_last_not_of(' ') + 1);
        if (!item.empty()) {
            out.push_back(item);
        }
        if (comma == std::string::npos) {
            break;
        }
        start = comma + 1;
    }
    return out;
}

}  // namespace

int main() {
    // A client that closes the socket mid-write must not take the harness down
    // with a SIGPIPE; a failed write is an ordinary "peer gone".
    std::signal(SIGPIPE, SIG_IGN);
    // A log file should see each line as it happens.
    std::setvbuf(stdout, nullptr, _IOLBF, 0);
    curl_global_init(CURL_GLOBAL_DEFAULT);

    harmony::AuthKeys keys = harmony::load_auth_keys();
    harmony::Gateway gateway = harmony::build_gateway(keys);
    std::vector<harmony::AgentDef> agents = harmony::load_agents();

    std::string store_error;
    std::string store_directory = harmony::Store::default_directory();
    std::unique_ptr<harmony::Store> store = harmony::Store::open(store_directory, store_error);
    if (!store) {
        std::cerr << "harmony-ai-harness: " << store_error << "\n";
        return 1;
    }

    // The API serves Harmony. Its turns run tools on this machine, so it
    // listens on loopback unless told otherwise.
    const char *host_env = std::getenv("HARMONY_HTTP_HOST");
    const char *port_env = std::getenv("HARMONY_HTTP_PORT");
    std::string http_host = host_env && *host_env ? host_env : "localhost";
    int http_port = port_env && *port_env ? std::atoi(port_env) : 3000;
    harmony::AccessPolicy policy;
    policy.token = environment("HARMONY_API_TOKEN");
    policy.hosts = environment_list("HARMONY_ALLOWED_HOSTS");
    policy.origins = environment_list("HARMONY_ALLOWED_ORIGINS");
    std::string clerk_key = environment("CLERK_PUBLISHABLE_KEY");
    std::string issuer = harmony::ClerkVerifier::issuer_from_key(clerk_key);
    if (!clerk_key.empty() && issuer.empty()) {
        std::cerr << "harmony-ai-harness: CLERK_PUBLISHABLE_KEY is not a Clerk publishable key\n";
        return 1;
    }
    policy.clerk = std::make_shared<harmony::ClerkVerifier>(issuer);
    policy.owner = environment("HARMONY_OWNER");
    if (!harmony::loopback_host(http_host) && policy.token.empty() && issuer.empty()) {
        std::cerr << "harmony-ai-harness: serving the API beyond this machine lets anyone who reaches "
                     "it run commands here; set HARMONY_API_TOKEN or CLERK_PUBLISHABLE_KEY first\n";
        return 1;
    }
    std::string users_directory = environment("HARMONY_USERS_DIR");
    if (users_directory.empty()) {
        users_directory = harmony::harmony_directory() + "/users";
    }
    harmony::Api api(*store, gateway, agents, keys, users_directory);
    harmony::HttpServer server([&api](const harmony::HttpRequest &request) { return api.handle(request); },
                               api.sockets(), "/api/realtime/ws");
    server.set_gate([&policy](harmony::HttpRequest &request) {
        return harmony::refuse_request(policy, request);
    });
    std::string listen_error;
    if (!server.listen(http_host, http_port, listen_error)) {
        std::cerr << "harmony-ai-harness: " << listen_error << "\n";
        return 1;
    }
    harmony::Tunnel::shared().start(harmony::tunnel_config_from_environment());

    std::cout << "harmony-ai-harness: storing in " << store_directory << "\n";
    if (!issuer.empty()) {
        std::cout << "harmony-ai-harness: signing in with Clerk at " << issuer << "; the owner is "
                  << (policy.owner.empty() ? "unset (HARMONY_OWNER)" : policy.owner) << "\n";
    }
    std::cout << "harmony-ai-harness: serving the API on http://" << http_host << ":" << http_port
              << "\n";

    server.run();
    return 0;
}
