// HTTP/3 over QUIC: ngtcp2 for the transport, nghttp3 for HTTP, OpenSSL for
// the handshake. Each request stream answers through the same Responder as an
// HTTP/1.1 connection, so every route works on both. Packets are written once
// per loop turn for every connection that has something to send.
#ifndef HARMONY_GATEWAY_QUIC_H
#define HARMONY_GATEWAY_QUIC_H

#include <nghttp3/nghttp3.h>
#include <ngtcp2/ngtcp2.h>
#include <ngtcp2/ngtcp2_crypto.h>
#include <ngtcp2/ngtcp2_crypto_ossl.h>
#include <openssl/ssl.h>
#include <uv.h>

#include <array>
#include <deque>
#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "http_server.h"

namespace gateway {

class QuicServer;
class QuicConnection;

class QuicStream : public Responder, public std::enable_shared_from_this<QuicStream> {
public:
    QuicStream(QuicConnection &connection, std::int64_t id) : connection_(connection), id_(id) {}
    ~QuicStream() override;

    void reply(int status, std::string_view content_type, std::string_view body) override;
    void open_stream(int status, std::string_view content_type) override;
    void send(std::string_view data) override;
    void close_stream() override;
    bool open() const override { return !gone_; }
    bool congested() const override { return gone_ || buffered_ > high_watermark; }
    void wait_for_drain() override { waiting_drain_ = true; }
    void attach(std::unique_ptr<Session> session) override { session_ = std::move(session); }
    std::weak_ptr<Responder> handle() override { return weak_from_this(); }

private:
    friend class QuicConnection;
    void submit(int status, std::string_view content_type, const std::string *length);
    void finish();
    void acked(std::uint64_t length);
    // Hands queued output to nghttp3.
    nghttp3_ssize read(nghttp3_vec *vec, std::size_t count, std::uint32_t *flags);
    void closed();

    QuicConnection &connection_;
    std::int64_t id_;
    Request request_;
    bool too_large_ = false;
    std::unique_ptr<Session> session_;
    std::deque<std::string> output_;
    std::size_t handed_ = 0;
    std::uint64_t acked_front_ = 0;
    std::size_t buffered_ = 0;
    bool responded_ = false;
    bool eof_ = false;
    bool gone_ = false;
    bool waiting_drain_ = false;
    bool needs_resume_ = false;
};

class QuicConnection {
public:
    QuicConnection(QuicServer &server, const sockaddr *remote, std::size_t remote_length);
    ~QuicConnection();

    bool start(const ngtcp2_pkt_hd &header, const ngtcp2_cid &scid);
    // Answers false when the connection must be dropped.
    bool receive(const std::uint8_t *data, std::size_t length, const sockaddr *remote, std::size_t remote_length);
    bool write();
    void expire();
    // Sends CONNECTION_CLOSE for a failed read, where there is one to send.
    void fail(int error);

    QuicServer &server() { return server_; }
    ngtcp2_conn *conn() { return conn_; }
    nghttp3_conn *h3() { return h3_; }
    void schedule();
    void resume(QuicStream &stream);

private:
    friend class QuicServer;
    friend class QuicStream;
    static const ngtcp2_callbacks &transport_callbacks();
    static const nghttp3_callbacks &http_callbacks();
    bool setup_http();
    void arm_timer();
    void consumed(std::int64_t stream_id, std::size_t length);
    std::shared_ptr<QuicStream> stream(std::int64_t id);

    QuicServer &server_;
    ngtcp2_conn *conn_ = nullptr;
    nghttp3_conn *h3_ = nullptr;
    SSL *ssl_ = nullptr;
    ngtcp2_crypto_ossl_ctx *ossl_ = nullptr;
    ngtcp2_crypto_conn_ref ref_{};
    sockaddr_storage remote_{};
    std::size_t remote_length_ = 0;
    uv_timer_t timer_;
    bool timer_open_ = false;
    bool dead_ = false;
    std::vector<std::string> ids_;
    std::unordered_map<std::int64_t, std::shared_ptr<QuicStream>> streams_;
};

class QuicServer {
public:
    QuicServer(uv_loop_t *loop, SSL_CTX *tls, Handler handler);
    ~QuicServer();

    bool listen(const std::string &host, int port, bool reuse_port, std::string &error);
    void close();

private:
    friend class QuicConnection;
    friend class QuicStream;
    void received(const std::uint8_t *data, std::size_t length, const sockaddr *remote);
    void version_negotiation(const ngtcp2_version_cid &cid, const sockaddr *remote);
    void send(const std::uint8_t *data, std::size_t length, const sockaddr *remote);
    void drop(QuicConnection *connection);
    void retire(std::unique_ptr<Session> session);
    void flush();

    uv_loop_t *loop_;
    SSL_CTX *tls_;
    Handler handler_;
    uv_udp_t udp_;
    uv_check_t check_;
    uv_idle_t idle_;
    bool listening_ = false;
    bool closed_ = false;
    sockaddr_storage local_{};
    std::size_t local_length_ = 0;
    std::array<std::uint8_t, 32> reset_secret_{};
    std::unordered_map<std::string, QuicConnection *> by_id_;
    std::unordered_set<QuicConnection *> connections_;
    std::unordered_set<QuicConnection *> dirty_;
    std::vector<std::unique_ptr<Session>> retired_;
};

}  // namespace gateway

#endif
