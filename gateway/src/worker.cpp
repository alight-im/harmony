#include "worker.h"

#include <cstdio>
#include <cstdlib>

namespace gateway {
namespace {

bool address(const std::string &host, int port, sockaddr_storage &out) {
    if (uv_ip4_addr(host.c_str(), port, reinterpret_cast<sockaddr_in *>(&out)) == 0) {
        return true;
    }
    return uv_ip6_addr(host.c_str(), port, reinterpret_cast<sockaddr_in6 *>(&out)) == 0;
}

}  // namespace

Worker::Worker(Shared &shared, int index) : shared_(shared), index_(index) {}

Worker::~Worker() {
    join();
}

void Worker::start(Listener listener) {
    uv_loop_init(&loop_);
    stop_signal_.data = this;
    uv_async_init(&loop_, &stop_signal_, [](uv_async_t *handle) {
        auto *self = static_cast<Worker *>(handle->data);
        self->server_->close();
        if (self->quic_) {
            self->quic_->close();
        }
        self->upstream_->close();
        uv_close(reinterpret_cast<uv_handle_t *>(&self->listener_), nullptr);
        uv_close(reinterpret_cast<uv_handle_t *>(handle), nullptr);
    });
    thread_ = std::thread([this, listener] { run(listener); });
}

void Worker::stop() {
    uv_async_send(&stop_signal_);
}

void Worker::join() {
    if (thread_.joinable()) {
        thread_.join();
    }
}

bool Worker::listen(const Listener &listener) {
    auto on_connection = [](uv_stream_t *stream, int status) {
        if (status == 0) {
            static_cast<Worker *>(stream->data)->server().accept(stream);
        }
    };
    uv_tcp_init(&loop_, &listener_);
    listener_.data = this;
    int error = 0;
    if (listener.shared_fd >= 0) {
        error = uv_tcp_open(&listener_, listener.shared_fd);
    } else {
        sockaddr_storage addr{};
        if (!address(listener.host, listener.port, addr)) {
            std::fprintf(stderr, "harmony-gateway: bad listen address %s\n", listener.host.c_str());
            return false;
        }
        error = uv_tcp_bind(&listener_, reinterpret_cast<const sockaddr *>(&addr), UV_TCP_REUSEPORT);
    }
    if (error == 0) {
        error = uv_listen(reinterpret_cast<uv_stream_t *>(&listener_), 4096, on_connection);
    }
    if (error != 0) {
        std::fprintf(stderr, "harmony-gateway: cannot listen on %s:%d: %s\n", listener.host.c_str(), listener.port,
                     uv_strerror(error));
        return false;
    }
    return true;
}

void Worker::run(Listener listener) {
    upstream_ = std::make_unique<Upstream>(&loop_);
    Handler handler = [this](Responder &connection, Request &request) { handle(*this, connection, request); };
    std::string alt_svc = shared_.tls ? "h3=\":" + std::to_string(listener.port) + "\"; ma=86400" : "";
    server_ = std::make_unique<Server>(&loop_, handler, alt_svc);
    if (!listen(listener)) {
        std::exit(1);
    }
#ifdef __linux__
    bool reuse_port = true;
#else
    // Without SO_REUSEPORT spreading datagrams by flow, one worker takes all
    // QUIC traffic so a connection's packets never land on another loop.
    bool reuse_port = false;
#endif
    if (shared_.tls && (reuse_port || index_ == 0)) {
        quic_ = std::make_unique<QuicServer>(&loop_, shared_.tls, handler);
        std::string error;
        if (!quic_->listen(listener.host, listener.port, reuse_port, error)) {
            std::fprintf(stderr, "harmony-gateway: %s\n", error.c_str());
            std::exit(1);
        }
    }
    if (index_ == 0) {
        touch_catalog();
    }
    uv_run(&loop_, UV_RUN_DEFAULT);
    uv_walk(
        &loop_,
        [](uv_handle_t *handle, void *) {
            if (!uv_is_closing(handle)) {
                uv_close(handle, nullptr);
            }
        },
        nullptr);
    uv_run(&loop_, UV_RUN_DEFAULT);
    quic_.reset();
    server_.reset();
    upstream_.reset();
    uv_loop_close(&loop_);
}

void Worker::with_catalog(std::function<void()> done) {
    if (shared_.catalog.fresh(now_ms())) {
        done();
        return;
    }
    catalog_waiters_.push_back(std::move(done));
    touch_catalog();
}

void Worker::touch_catalog() {
    if (loading_catalog_ || shared_.catalog.fresh(now_ms())) {
        return;
    }
    loading_catalog_ = true;
    load_catalog(*upstream_, shared_.registry, shared_.catalog, [this] {
        loading_catalog_ = false;
        std::vector<std::function<void()>> waiters;
        waiters.swap(catalog_waiters_);
        for (auto &waiter : waiters) {
            waiter();
        }
    });
}

}  // namespace gateway
