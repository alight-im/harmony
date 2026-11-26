// One event loop per core, sharing nothing on the hot path: each worker
// accepts its own connections and keeps its own provider connection pool.
#ifndef HARMONY_GATEWAY_WORKER_H
#define HARMONY_GATEWAY_WORKER_H

#include <uv.h>

#include <functional>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "catalog.h"
#include "http_server.h"
#include "keys.h"
#include "quic.h"
#include "quota.h"
#include "upstream.h"

namespace gateway {

struct Shared {
    explicit Shared(Config config) : registry(std::move(config)) {}
    Registry registry;
    // The HTTP/3 listener's TLS, or null when QUIC is off.
    SSL_CTX *tls = nullptr;
    Catalog catalog;
    UsageCache codex_usage;
};

struct Listener {
    std::string host;
    int port = 0;
    // A socket every worker accepts from, where the kernel cannot spread
    // connections over one socket per worker; -1 to bind with SO_REUSEPORT.
    int shared_fd = -1;
};

class Worker {
public:
    Worker(Shared &shared, int index);
    ~Worker();
    Worker(const Worker &) = delete;
    Worker &operator=(const Worker &) = delete;

    void start(Listener listener);
    // Safe from any thread.
    void stop();
    void join();

    Shared &shared() { return shared_; }
    Upstream &upstream() { return *upstream_; }
    Server &server() { return *server_; }
    int index() const { return index_; }

    // Runs `done` on this loop once the catalog is loaded, loading it when stale.
    void with_catalog(std::function<void()> done);
    // Starts a reload when the catalog is stale, without waiting for it.
    void touch_catalog();

private:
    void run(Listener listener);
    bool listen(const Listener &listener);

    Shared &shared_;
    int index_;
    uv_loop_t loop_;
    uv_tcp_t listener_;
    uv_async_t stop_signal_;
    std::unique_ptr<Upstream> upstream_;
    std::unique_ptr<Server> server_;
    std::unique_ptr<QuicServer> quic_;
    std::thread thread_;
    bool loading_catalog_ = false;
    std::vector<std::function<void()>> catalog_waiters_;
};

// Answers one request.
void handle(Worker &worker, Responder &connection, Request &request);

}  // namespace gateway

#endif
