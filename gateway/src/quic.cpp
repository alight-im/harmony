#include "quic.h"

#include <openssl/rand.h>

#include <cstdio>
#include <cstring>

namespace gateway {
namespace {

constexpr std::size_t id_length = 18;
constexpr std::size_t max_packet = 1500;
constexpr int packets_per_turn = 64;

ngtcp2_tstamp timestamp() {
    return uv_hrtime();
}

std::string id_key(const std::uint8_t *data, std::size_t length) {
    return std::string(reinterpret_cast<const char *>(data), length);
}

QuicConnection *owner(void *user_data) {
    return static_cast<QuicConnection *>(user_data);
}

void random_bytes(std::uint8_t *dest, std::size_t length) {
    RAND_bytes(dest, static_cast<int>(length));
}

}  // namespace

QuicConnection::QuicConnection(QuicServer &server, const sockaddr *remote, std::size_t remote_length)
    : server_(server), remote_length_(remote_length) {
    std::memcpy(&remote_, remote, remote_length);
}

QuicConnection::~QuicConnection() {
    for (auto &[id, stream] : streams_) {
        stream->closed();
    }
    streams_.clear();
    if (h3_) {
        nghttp3_conn_del(h3_);
    }
    if (conn_) {
        ngtcp2_conn_del(conn_);
    }
    if (ossl_) {
        ngtcp2_crypto_ossl_ctx_del(ossl_);
    }
    if (ssl_) {
        SSL_set_app_data(ssl_, nullptr);
        SSL_free(ssl_);
    }
}

const ngtcp2_callbacks &QuicConnection::transport_callbacks() {
    static const ngtcp2_callbacks callbacks = [] {
        ngtcp2_callbacks c{};
        c.recv_client_initial = ngtcp2_crypto_recv_client_initial_cb;
        c.recv_crypto_data = ngtcp2_crypto_recv_crypto_data_cb;
        c.encrypt = ngtcp2_crypto_encrypt_cb;
        c.decrypt = ngtcp2_crypto_decrypt_cb;
        c.hp_mask = ngtcp2_crypto_hp_mask_cb;
        c.update_key = ngtcp2_crypto_update_key_cb;
        c.delete_crypto_aead_ctx = ngtcp2_crypto_delete_crypto_aead_ctx_cb;
        c.delete_crypto_cipher_ctx = ngtcp2_crypto_delete_crypto_cipher_ctx_cb;
        c.get_path_challenge_data = ngtcp2_crypto_get_path_challenge_data_cb;
        c.version_negotiation = ngtcp2_crypto_version_negotiation_cb;
        c.rand = [](std::uint8_t *dest, std::size_t length, const ngtcp2_rand_ctx *) { random_bytes(dest, length); };
        c.get_new_connection_id2 = [](ngtcp2_conn *, ngtcp2_cid *cid, ngtcp2_stateless_reset_token *token,
                                      std::size_t length, void *user_data) {
            QuicConnection *self = owner(user_data);
            random_bytes(cid->data, length);
            cid->datalen = length;
            ngtcp2_crypto_generate_stateless_reset_token(token->data, self->server_.reset_secret_.data(),
                                                         self->server_.reset_secret_.size(), cid);
            std::string key = id_key(cid->data, cid->datalen);
            self->ids_.push_back(key);
            self->server_.by_id_[key] = self;
            return 0;
        };
        c.remove_connection_id = [](ngtcp2_conn *, const ngtcp2_cid *cid, void *user_data) {
            owner(user_data)->server_.by_id_.erase(id_key(cid->data, cid->datalen));
            return 0;
        };
        c.handshake_completed = [](ngtcp2_conn *, void *user_data) {
            return owner(user_data)->setup_http() ? 0 : NGTCP2_ERR_CALLBACK_FAILURE;
        };
        c.recv_stream_data = [](ngtcp2_conn *, std::uint32_t flags, std::int64_t stream_id, std::uint64_t,
                                const std::uint8_t *data, std::size_t length, void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            if (!self->h3_ && !self->setup_http()) {
                return NGTCP2_ERR_CALLBACK_FAILURE;
            }
            nghttp3_ssize used = nghttp3_conn_read_stream2(self->h3_, stream_id, data, length,
                                                           flags & NGTCP2_STREAM_DATA_FLAG_FIN, timestamp());
            if (used < 0) {
                return NGTCP2_ERR_CALLBACK_FAILURE;
            }
            self->consumed(stream_id, static_cast<std::size_t>(used));
            return 0;
        };
        c.acked_stream_data_offset = [](ngtcp2_conn *, std::int64_t stream_id, std::uint64_t, std::uint64_t length,
                                        void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            if (self->h3_ && nghttp3_conn_add_ack_offset(self->h3_, stream_id, length) != 0) {
                return NGTCP2_ERR_CALLBACK_FAILURE;
            }
            return 0;
        };
        c.stream_close = [](ngtcp2_conn *, std::uint32_t flags, std::int64_t stream_id, std::uint64_t code,
                            void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            if (!(flags & NGTCP2_STREAM_CLOSE_FLAG_APP_ERROR_CODE_SET)) {
                code = NGHTTP3_H3_NO_ERROR;
            }
            if (self->h3_) {
                int rv = nghttp3_conn_close_stream(self->h3_, stream_id, code);
                if (rv != 0 && rv != NGHTTP3_ERR_STREAM_NOT_FOUND) {
                    return NGTCP2_ERR_CALLBACK_FAILURE;
                }
            }
            return 0;
        };
        auto shutdown_read = [](ngtcp2_conn *, std::int64_t stream_id, std::uint64_t, void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            if (self->h3_) {
                nghttp3_conn_shutdown_stream_read(self->h3_, stream_id);
            }
            return 0;
        };
        c.stream_stop_sending = shutdown_read;
        c.stream_reset = [](ngtcp2_conn *, std::int64_t stream_id, std::uint64_t, std::uint64_t, void *user_data,
                            void *) {
            QuicConnection *self = owner(user_data);
            if (self->h3_) {
                nghttp3_conn_shutdown_stream_read(self->h3_, stream_id);
            }
            return 0;
        };
        c.extend_max_remote_streams_bidi = [](ngtcp2_conn *, std::uint64_t max_streams, void *user_data) {
            QuicConnection *self = owner(user_data);
            if (self->h3_) {
                nghttp3_conn_set_max_client_streams_bidi(self->h3_, max_streams);
            }
            return 0;
        };
        c.extend_max_stream_data = [](ngtcp2_conn *, std::int64_t stream_id, std::uint64_t, void *user_data,
                                      void *) {
            QuicConnection *self = owner(user_data);
            if (self->h3_ && nghttp3_conn_unblock_stream(self->h3_, stream_id) != 0) {
                return NGTCP2_ERR_CALLBACK_FAILURE;
            }
            return 0;
        };
        return c;
    }();
    return callbacks;
}

bool QuicConnection::start(const ngtcp2_pkt_hd &header, const ngtcp2_cid &scid) {
    ngtcp2_settings settings;
    ngtcp2_settings_default(&settings);
    settings.initial_ts = timestamp();
    settings.cc_algo = NGTCP2_CC_ALGO_BBR;
    settings.max_window = 64u << 20;
    settings.max_stream_window = 16u << 20;

    ngtcp2_transport_params params;
    ngtcp2_transport_params_default(&params);
    params.initial_max_stream_data_bidi_local = 1u << 20;
    params.initial_max_stream_data_bidi_remote = 4u << 20;
    params.initial_max_stream_data_uni = 1u << 20;
    params.initial_max_data = 16u << 20;
    params.initial_max_streams_bidi = 1000;
    params.initial_max_streams_uni = 3;
    params.max_idle_timeout = 120 * NGTCP2_SECONDS;
    params.active_connection_id_limit = 7;
    params.original_dcid = header.dcid;
    params.original_dcid_present = 1;
    params.stateless_reset_token_present = 1;
    ngtcp2_crypto_generate_stateless_reset_token(params.stateless_reset_token, server_.reset_secret_.data(),
                                                 server_.reset_secret_.size(), &scid);

    ngtcp2_path path{};
    path.local.addr = reinterpret_cast<ngtcp2_sockaddr *>(&server_.local_);
    path.local.addrlen = static_cast<ngtcp2_socklen>(server_.local_length_);
    path.remote.addr = reinterpret_cast<ngtcp2_sockaddr *>(&remote_);
    path.remote.addrlen = static_cast<ngtcp2_socklen>(remote_length_);
    if (ngtcp2_conn_server_new(&conn_, &header.scid, &scid, &path, header.version, &transport_callbacks(),
                               &settings, &params, nullptr, this) != 0) {
        return false;
    }
    ssl_ = SSL_new(server_.tls_);
    if (!ssl_ || ngtcp2_crypto_ossl_ctx_new(&ossl_, ssl_) != 0 ||
        ngtcp2_crypto_ossl_configure_server_session(ssl_) != 0) {
        return false;
    }
    ref_.get_conn = [](ngtcp2_crypto_conn_ref *ref) { return static_cast<QuicConnection *>(ref->user_data)->conn_; };
    ref_.user_data = this;
    SSL_set_app_data(ssl_, &ref_);
    SSL_set_accept_state(ssl_);
    ngtcp2_conn_set_tls_native_handle(conn_, ossl_);

    uv_timer_init(server_.loop_, &timer_);
    timer_.data = this;
    timer_open_ = true;
    for (const ngtcp2_cid *id : {&scid, &header.dcid}) {
        std::string key = id_key(id->data, id->datalen);
        ids_.push_back(key);
        server_.by_id_[key] = this;
    }
    return true;
}

bool QuicConnection::receive(const std::uint8_t *data, std::size_t length, const sockaddr *remote,
                             std::size_t remote_length) {
    ngtcp2_path path{};
    path.local.addr = reinterpret_cast<ngtcp2_sockaddr *>(&server_.local_);
    path.local.addrlen = static_cast<ngtcp2_socklen>(server_.local_length_);
    path.remote.addr = const_cast<ngtcp2_sockaddr *>(reinterpret_cast<const ngtcp2_sockaddr *>(remote));
    path.remote.addrlen = static_cast<ngtcp2_socklen>(remote_length);
    ngtcp2_pkt_info info{};
    int rv = ngtcp2_conn_read_pkt(conn_, &path, &info, data, length, timestamp());
    if (rv != 0) {
        fail(rv);
        return false;
    }
    std::memcpy(&remote_, remote, remote_length);
    remote_length_ = remote_length;
    schedule();
    return true;
}

void QuicConnection::fail(int error) {
    if (error == NGTCP2_ERR_DRAINING || error == NGTCP2_ERR_DROP_CONN || error == NGTCP2_ERR_IDLE_CLOSE ||
        ngtcp2_conn_in_closing_period(conn_) || ngtcp2_conn_in_draining_period(conn_)) {
        return;
    }
    ngtcp2_ccerr reason;
    ngtcp2_ccerr_default(&reason);
    ngtcp2_ccerr_set_liberr(&reason, error, nullptr, 0);
    ngtcp2_path_storage storage;
    ngtcp2_path_storage_zero(&storage);
    ngtcp2_pkt_info info{};
    std::uint8_t packet[max_packet];
    ngtcp2_ssize written =
        ngtcp2_conn_write_connection_close(conn_, &storage.path, &info, packet, sizeof(packet), &reason, timestamp());
    if (written > 0) {
        server_.send(packet, static_cast<std::size_t>(written), reinterpret_cast<const sockaddr *>(storage.path.remote.addr));
    }
}

void QuicConnection::schedule() {
    if (!dead_) {
        server_.dirty_.insert(this);
        uv_idle_start(&server_.idle_, [](uv_idle_t *) {});
    }
}

void QuicConnection::resume(QuicStream &stream) {
    stream.needs_resume_ = true;
    schedule();
}

void QuicConnection::consumed(std::int64_t stream_id, std::size_t length) {
    ngtcp2_conn_extend_max_stream_offset(conn_, stream_id, length);
    ngtcp2_conn_extend_max_offset(conn_, length);
}

bool QuicConnection::write() {
    for (auto &[id, stream] : streams_) {
        if (stream->needs_resume_ && h3_) {
            stream->needs_resume_ = false;
            nghttp3_conn_resume_stream(h3_, id);
        }
    }
    ngtcp2_path_storage storage;
    ngtcp2_path_storage_zero(&storage);
    ngtcp2_pkt_info info{};
    std::uint8_t packet[max_packet];
    std::size_t limit = std::min<std::size_t>(max_packet, ngtcp2_conn_get_path_max_tx_udp_payload_size(conn_));
    ngtcp2_tstamp now = timestamp();
    for (int sent = 0; sent < packets_per_turn;) {
        std::int64_t stream_id = -1;
        int fin = 0;
        nghttp3_vec vec[16];
        nghttp3_ssize count = 0;
        if (h3_ && ngtcp2_conn_get_max_data_left(conn_)) {
            count = nghttp3_conn_writev_stream(h3_, &stream_id, &fin, vec, 16);
            if (count < 0) {
                fail(NGTCP2_ERR_INTERNAL);
                return false;
            }
        }
        ngtcp2_ssize taken = -1;
        std::uint32_t flags = NGTCP2_WRITE_STREAM_FLAG_MORE | (fin ? NGTCP2_WRITE_STREAM_FLAG_FIN : 0);
        ngtcp2_ssize written = ngtcp2_conn_writev_stream(conn_, &storage.path, &info, packet, limit, &taken, flags,
                                                         stream_id, reinterpret_cast<const ngtcp2_vec *>(vec),
                                                         static_cast<std::size_t>(count), now);
        if (written < 0) {
            if (written == NGTCP2_ERR_STREAM_DATA_BLOCKED) {
                nghttp3_conn_block_stream(h3_, stream_id);
                continue;
            }
            if (written == NGTCP2_ERR_STREAM_SHUT_WR) {
                nghttp3_conn_shutdown_stream_write(h3_, stream_id);
                continue;
            }
            if (written == NGTCP2_ERR_WRITE_MORE) {
                nghttp3_conn_add_write_offset(h3_, stream_id, static_cast<std::size_t>(taken));
                continue;
            }
            fail(static_cast<int>(written));
            return false;
        }
        if (taken >= 0) {
            nghttp3_conn_add_write_offset(h3_, stream_id, static_cast<std::size_t>(taken));
        }
        if (written == 0) {
            ngtcp2_conn_update_pkt_tx_time(conn_, now);
            arm_timer();
            return true;
        }
        server_.send(packet, static_cast<std::size_t>(written), reinterpret_cast<const sockaddr *>(storage.path.remote.addr));
        ++sent;
    }
    ngtcp2_conn_update_pkt_tx_time(conn_, now);
    arm_timer();
    schedule();
    return true;
}

void QuicConnection::arm_timer() {
    ngtcp2_tstamp expiry = ngtcp2_conn_get_expiry(conn_);
    if (expiry == UINT64_MAX) {
        uv_timer_stop(&timer_);
        return;
    }
    ngtcp2_tstamp now = timestamp();
    std::uint64_t ms = expiry <= now ? 0 : (expiry - now) / NGTCP2_MILLISECONDS + 1;
    uv_timer_start(&timer_, [](uv_timer_t *timer) { static_cast<QuicConnection *>(timer->data)->expire(); }, ms, 0);
}

void QuicConnection::expire() {
    int rv = ngtcp2_conn_handle_expiry(conn_, timestamp());
    if (rv != 0) {
        fail(rv);
        server_.drop(this);
        return;
    }
    if (!write()) {
        server_.drop(this);
    }
}

QuicServer::QuicServer(uv_loop_t *loop, SSL_CTX *tls, Handler handler)
    : loop_(loop), tls_(tls), handler_(std::move(handler)) {
    RAND_bytes(reset_secret_.data(), static_cast<int>(reset_secret_.size()));
    uv_check_init(loop_, &check_);
    check_.data = this;
    uv_check_start(&check_, [](uv_check_t *handle) { static_cast<QuicServer *>(handle->data)->flush(); });
    uv_idle_init(loop_, &idle_);
    idle_.data = this;
}

QuicServer::~QuicServer() {
    close();
}

bool QuicServer::listen(const std::string &host, int port, bool reuse_port, std::string &error) {
    if (uv_ip4_addr(host.c_str(), port, reinterpret_cast<sockaddr_in *>(&local_)) == 0) {
        local_length_ = sizeof(sockaddr_in);
    } else if (uv_ip6_addr(host.c_str(), port, reinterpret_cast<sockaddr_in6 *>(&local_)) == 0) {
        local_length_ = sizeof(sockaddr_in6);
    } else {
        error = "bad listen address " + host;
        return false;
    }
    uv_udp_init(loop_, &udp_);
    udp_.data = this;
    listening_ = true;
    int rv = uv_udp_bind(&udp_, reinterpret_cast<const sockaddr *>(&local_), reuse_port ? UV_UDP_REUSEPORT : UV_UDP_REUSEADDR);
    if (rv == 0) {
        int size = 8 << 20;
        uv_recv_buffer_size(reinterpret_cast<uv_handle_t *>(&udp_), &size);
        size = 8 << 20;
        uv_send_buffer_size(reinterpret_cast<uv_handle_t *>(&udp_), &size);
        rv = uv_udp_recv_start(
            &udp_,
            [](uv_handle_t *, std::size_t, uv_buf_t *buf) {
                static thread_local char buffer[64 * 1024];
                *buf = uv_buf_init(buffer, sizeof(buffer));
            },
            [](uv_udp_t *handle, ssize_t count, const uv_buf_t *buf, const sockaddr *addr, unsigned) {
                if (count > 0 && addr) {
                    static_cast<QuicServer *>(handle->data)
                        ->received(reinterpret_cast<const std::uint8_t *>(buf->base), static_cast<std::size_t>(count), addr);
                }
            });
    }
    if (rv != 0) {
        error = std::string("cannot listen for QUIC: ") + uv_strerror(rv);
        return false;
    }
    return true;
}

void QuicServer::received(const std::uint8_t *data, std::size_t length, const sockaddr *remote) {
    std::size_t remote_length = remote->sa_family == AF_INET6 ? sizeof(sockaddr_in6) : sizeof(sockaddr_in);
    ngtcp2_version_cid cid;
    int rv = ngtcp2_pkt_decode_version_cid(&cid, data, length, id_length);
    if (rv == NGTCP2_ERR_VERSION_NEGOTIATION) {
        version_negotiation(cid, remote);
        return;
    }
    if (rv != 0) {
        return;
    }
    auto found = by_id_.find(id_key(cid.dcid, cid.dcidlen));
    QuicConnection *connection = found == by_id_.end() ? nullptr : found->second;
    if (!connection) {
        ngtcp2_pkt_hd header;
        if (closed_ || ngtcp2_accept(&header, data, length) != 0) {
            return;
        }
        ngtcp2_cid scid;
        scid.datalen = id_length;
        RAND_bytes(scid.data, static_cast<int>(id_length));
        connection = new QuicConnection(*this, remote, remote_length);
        connections_.insert(connection);
        if (!connection->start(header, scid)) {
            drop(connection);
            return;
        }
    }
    if (!connection->receive(data, length, remote, remote_length)) {
        drop(connection);
    }
}

void QuicServer::version_negotiation(const ngtcp2_version_cid &cid, const sockaddr *remote) {
    std::uint8_t packet[max_packet];
    std::uint32_t versions[] = {NGTCP2_PROTO_VER_V1, NGTCP2_PROTO_VER_V2};
    std::uint8_t unused;
    RAND_bytes(&unused, 1);
    ngtcp2_ssize written = ngtcp2_pkt_write_version_negotiation(packet, sizeof(packet), unused, cid.scid, cid.scidlen,
                                                                cid.dcid, cid.dcidlen, versions, 2);
    if (written > 0) {
        send(packet, static_cast<std::size_t>(written), remote);
    }
}

void QuicServer::send(const std::uint8_t *data, std::size_t length, const sockaddr *remote) {
    uv_buf_t buf = uv_buf_init(const_cast<char *>(reinterpret_cast<const char *>(data)), static_cast<unsigned>(length));
    // A full socket buffer loses the packet; QUIC resends what is lost.
    uv_udp_try_send(&udp_, &buf, 1, remote);
}

void QuicServer::drop(QuicConnection *connection) {
    if (connection->dead_) {
        return;
    }
    connection->dead_ = true;
    for (const std::string &id : connection->ids_) {
        auto found = by_id_.find(id);
        if (found != by_id_.end() && found->second == connection) {
            by_id_.erase(found);
        }
    }
    connections_.erase(connection);
    dirty_.erase(connection);
    if (!connection->timer_open_) {
        delete connection;
        return;
    }
    uv_timer_stop(&connection->timer_);
    uv_close(reinterpret_cast<uv_handle_t *>(&connection->timer_),
             [](uv_handle_t *handle) { delete static_cast<QuicConnection *>(handle->data); });
}

void QuicServer::retire(std::unique_ptr<Session> session) {
    retired_.push_back(std::move(session));
    uv_idle_start(&idle_, [](uv_idle_t *) {});
}

void QuicServer::flush() {
    retired_.clear();
    std::vector<QuicConnection *> ready(dirty_.begin(), dirty_.end());
    dirty_.clear();
    for (QuicConnection *connection : ready) {
        if (!connection->dead_ && !connection->write()) {
            drop(connection);
        }
    }
    if (dirty_.empty() && retired_.empty()) {
        uv_idle_stop(&idle_);
    }
}

void QuicServer::close() {
    if (closed_) {
        return;
    }
    closed_ = true;
    std::vector<QuicConnection *> open(connections_.begin(), connections_.end());
    for (QuicConnection *connection : open) {
        connection->fail(NGTCP2_ERR_INTERNAL);
        drop(connection);
    }
    retired_.clear();
    uv_check_stop(&check_);
    uv_idle_stop(&idle_);
    uv_close(reinterpret_cast<uv_handle_t *>(&check_), nullptr);
    uv_close(reinterpret_cast<uv_handle_t *>(&idle_), nullptr);
    if (listening_) {
        uv_close(reinterpret_cast<uv_handle_t *>(&udp_), nullptr);
    }
}

}  // namespace gateway
