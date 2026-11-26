// harmony-gateway: one endpoint in front of every model provider.
#include <curl/curl.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#include <uv.h>

#include <csignal>
#include <cstdio>
#include <cstring>
#include <memory>
#include <thread>
#include <vector>

#include "login.h"
#include "tls.h"
#include "worker.h"

namespace {

// One listening socket for every worker, where SO_REUSEPORT does not spread
// connections across sockets.
int shared_socket(const std::string &host, int port) {
    sockaddr_storage addr{};
    socklen_t length = sizeof(sockaddr_in);
    if (uv_ip4_addr(host.c_str(), port, reinterpret_cast<sockaddr_in *>(&addr)) != 0) {
        if (uv_ip6_addr(host.c_str(), port, reinterpret_cast<sockaddr_in6 *>(&addr)) != 0) {
            return -1;
        }
        length = sizeof(sockaddr_in6);
    }
    int fd = ::socket(addr.ss_family, SOCK_STREAM, 0);
    if (fd < 0) {
        return -1;
    }
    int on = 1;
    ::setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
    if (::bind(fd, reinterpret_cast<sockaddr *>(&addr), length) != 0 || ::listen(fd, 4096) != 0) {
        ::close(fd);
        return -1;
    }
    ::fcntl(fd, F_SETFL, ::fcntl(fd, F_GETFL) | O_NONBLOCK);
    return fd;
}

}  // namespace

int main(int argc, char **argv) {
    std::string path = gateway::default_config_path();
    for (int index = 1; index + 1 < argc; ++index) {
        if (std::strcmp(argv[index], "--config") == 0) {
            path = argv[index + 1];
        }
    }
    if (argc >= 3 && std::strcmp(argv[1], "login") == 0 && std::strcmp(argv[2], "codex") == 0) {
        return gateway::login_codex(path, argc >= 4 && argv[3][0] != '-' ? argv[3] : "chatgpt");
    }
    std::string error;
    std::optional<gateway::Config> config = gateway::load_config(path, error);
    if (!config) {
        std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
        return 1;
    }
    if (config->tokens.empty()) {
        std::fprintf(stderr, "harmony-gateway: no tokens in %s; every request will be refused\n", path.c_str());
    }
    std::signal(SIGPIPE, SIG_IGN);
    curl_global_init(CURL_GLOBAL_ALL);

    int count = config->workers > 0 ? config->workers : static_cast<int>(std::thread::hardware_concurrency());
    count = count > 0 ? count : 1;
    gateway::Listener listener;
    listener.host = config->host;
    listener.port = config->port;
    bool quic = config->quic;
    std::string cert = config->tls_cert;
    std::string key = config->tls_key;
    auto shared = std::make_unique<gateway::Shared>(std::move(*config));
    if (quic) {
        if (!gateway::ensure_certificate(cert, key, error) ||
            !(shared->tls = gateway::quic_tls_context(cert, key, error))) {
            std::fprintf(stderr, "harmony-gateway: HTTP/3 is off: %s\n", error.c_str());
        }
    }
    shared->registry.start_refresher();

    int shared_fd = -1;
#ifndef __linux__
    shared_fd = shared_socket(listener.host, listener.port);
    if (shared_fd < 0) {
        std::fprintf(stderr, "harmony-gateway: cannot listen on %s:%d: %s\n", listener.host.c_str(), listener.port,
                     std::strerror(errno));
        return 1;
    }
#endif
    std::vector<std::unique_ptr<gateway::Worker>> workers;
    for (int index = 0; index < count; ++index) {
        gateway::Listener own = listener;
        own.shared_fd = shared_fd >= 0 ? ::dup(shared_fd) : -1;
        workers.push_back(std::make_unique<gateway::Worker>(*shared, index));
        workers.back()->start(own);
    }
    if (shared_fd >= 0) {
        ::close(shared_fd);
    }
    std::fprintf(stderr, "harmony-gateway: listening on %s:%d with %d workers%s\n", listener.host.c_str(),
                 listener.port, count, shared->tls ? ", HTTP/3 on UDP" : "");

    uv_loop_t *loop = uv_default_loop();
    uv_signal_t interrupt;
    uv_signal_t terminate;
    auto stop = [](uv_signal_t *handle, int) {
        auto *all = static_cast<std::vector<std::unique_ptr<gateway::Worker>> *>(handle->data);
        for (auto &worker : *all) {
            worker->stop();
        }
        uv_stop(handle->loop);
    };
    for (uv_signal_t *handle : {&interrupt, &terminate}) {
        uv_signal_init(loop, handle);
        handle->data = &workers;
    }
    uv_signal_start(&interrupt, stop, SIGINT);
    uv_signal_start(&terminate, stop, SIGTERM);
    uv_run(loop, UV_RUN_DEFAULT);
    for (auto &worker : workers) {
        worker->join();
    }
    workers.clear();
    if (shared->tls) {
        SSL_CTX_free(shared->tls);
    }
    shared.reset();
    curl_global_cleanup();
    return 0;
}
