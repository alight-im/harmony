// HTTP/3 requests and answers on a QUIC connection.
#include <cctype>

#include "quic.h"

namespace gateway {
namespace {

constexpr std::size_t max_body = 64u << 20;
constexpr std::size_t coalesce_limit = 16u << 10;

QuicConnection *owner(void *user_data) {
    return static_cast<QuicConnection *>(user_data);
}

QuicStream *stream_of(void *stream_user_data) {
    return static_cast<QuicStream *>(stream_user_data);
}

nghttp3_nv header(std::string_view name, std::string_view value) {
    return nghttp3_nv{reinterpret_cast<const std::uint8_t *>(name.data()),
                      reinterpret_cast<const std::uint8_t *>(value.data()), name.size(), value.size(),
                      NGHTTP3_NV_FLAG_NONE};
}

}  // namespace

const nghttp3_callbacks &QuicConnection::http_callbacks() {
    static const nghttp3_callbacks callbacks = [] {
        nghttp3_callbacks c{};
        c.acked_stream_data = [](nghttp3_conn *, std::int64_t, std::uint64_t length, void *, void *stream_user_data) {
            if (QuicStream *stream = stream_of(stream_user_data)) {
                stream->acked(length);
            }
            return 0;
        };
        c.stream_close = [](nghttp3_conn *, std::int64_t stream_id, std::uint64_t, void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            if (ngtcp2_is_bidi_stream(stream_id)) {
                ngtcp2_conn_extend_max_streams_bidi(self->conn_, 1);
            }
            auto found = self->streams_.find(stream_id);
            if (found != self->streams_.end()) {
                std::shared_ptr<QuicStream> stream = std::move(found->second);
                self->streams_.erase(found);
                stream->closed();
            }
            return 0;
        };
        c.recv_data = [](nghttp3_conn *, std::int64_t stream_id, const std::uint8_t *data, std::size_t length,
                         void *user_data, void *stream_user_data) {
            QuicConnection *self = owner(user_data);
            self->consumed(stream_id, length);
            QuicStream *stream = stream_of(stream_user_data);
            if (!stream) {
                return 0;
            }
            if (stream->request_.body.size() + length > max_body) {
                stream->too_large_ = true;
                return 0;
            }
            stream->request_.body.append(reinterpret_cast<const char *>(data), length);
            return 0;
        };
        c.deferred_consume = [](nghttp3_conn *, std::int64_t stream_id, std::size_t consumed, void *user_data,
                                void *) {
            owner(user_data)->consumed(stream_id, consumed);
            return 0;
        };
        c.begin_headers = [](nghttp3_conn *h3, std::int64_t stream_id, void *user_data, void *) {
            QuicConnection *self = owner(user_data);
            nghttp3_conn_set_stream_user_data(h3, stream_id, self->stream(stream_id).get());
            return 0;
        };
        c.recv_header = [](nghttp3_conn *, std::int64_t, std::int32_t, nghttp3_rcbuf *name, nghttp3_rcbuf *value,
                           std::uint8_t, void *, void *stream_user_data) {
            QuicStream *stream = stream_of(stream_user_data);
            if (!stream) {
                return 0;
            }
            nghttp3_vec key = nghttp3_rcbuf_get_buf(name);
            nghttp3_vec text = nghttp3_rcbuf_get_buf(value);
            std::string_view field(reinterpret_cast<const char *>(key.base), key.len);
            std::string_view content(reinterpret_cast<const char *>(text.base), text.len);
            Request &request = stream->request_;
            if (field == ":method") {
                request.method.assign(content);
            } else if (field == ":path") {
                std::size_t mark = content.find('?');
                request.path.assign(content.substr(0, mark));
                if (mark != std::string_view::npos) {
                    request.query.assign(content.substr(mark + 1));
                }
            } else if (!field.empty() && field.front() != ':' && request.headers.size() < 128) {
                request.headers.push_back(Header{std::string(field), std::string(content)});
            }
            return 0;
        };
        c.end_stream = [](nghttp3_conn *, std::int64_t, void *user_data, void *stream_user_data) {
            QuicStream *stream = stream_of(stream_user_data);
            if (!stream || stream->responded_) {
                return 0;
            }
            if (stream->too_large_) {
                stream->reply_json(413, R"({"error":{"message":"request body too large","type":"invalid_request_error"}})");
                return 0;
            }
            stream->request_.received_at = now_ms();
            std::shared_ptr<QuicStream> keep = stream->shared_from_this();
            owner(user_data)->server_.handler_(*stream, stream->request_);
            return 0;
        };
        auto stop = [](nghttp3_conn *, std::int64_t stream_id, std::uint64_t code, void *user_data, void *) {
            ngtcp2_conn_shutdown_stream_write(owner(user_data)->conn_, 0, stream_id, code);
            return 0;
        };
        c.stop_sending = stop;
        c.reset_stream = stop;
        return c;
    }();
    return callbacks;
}

bool QuicConnection::setup_http() {
    if (h3_) {
        return true;
    }
    nghttp3_settings settings;
    nghttp3_settings_default(&settings);
    settings.qpack_max_dtable_capacity = 4096;
    settings.qpack_blocked_streams = 100;
    if (nghttp3_conn_server_new(&h3_, &http_callbacks(), &settings, nghttp3_mem_default(), this) != 0) {
        return false;
    }
    const ngtcp2_transport_params *params = ngtcp2_conn_get_local_transport_params(conn_);
    nghttp3_conn_set_max_client_streams_bidi(h3_, params->initial_max_streams_bidi);
    std::int64_t control = 0;
    std::int64_t encoder = 0;
    std::int64_t decoder = 0;
    return ngtcp2_conn_open_uni_stream(conn_, &control, nullptr) == 0 &&
           nghttp3_conn_bind_control_stream(h3_, control) == 0 &&
           ngtcp2_conn_open_uni_stream(conn_, &encoder, nullptr) == 0 &&
           ngtcp2_conn_open_uni_stream(conn_, &decoder, nullptr) == 0 &&
           nghttp3_conn_bind_qpack_streams(h3_, encoder, decoder) == 0;
}

std::shared_ptr<QuicStream> QuicConnection::stream(std::int64_t id) {
    std::shared_ptr<QuicStream> &slot = streams_[id];
    if (!slot) {
        slot = std::make_shared<QuicStream>(*this, id);
    }
    return slot;
}

QuicStream::~QuicStream() {
    closed();
}

void QuicStream::closed() {
    if (gone_) {
        return;
    }
    gone_ = true;
    if (session_) {
        session_->on_abort();
        session_.reset();
    }
}

void QuicStream::submit(int status, std::string_view content_type, const std::string *length) {
    responded_ = true;
    std::string code = std::to_string(status);
    std::vector<nghttp3_nv> headers = {header(":status", code), header("content-type", content_type)};
    if (length) {
        headers.push_back(header("content-length", *length));
    } else {
        headers.push_back(header("cache-control", "no-cache"));
    }
    nghttp3_data_reader reader{[](nghttp3_conn *, std::int64_t, nghttp3_vec *vec, std::size_t count,
                                  std::uint32_t *flags, void *, void *stream_user_data) {
        QuicStream *stream = stream_of(stream_user_data);
        return stream ? stream->read(vec, count, flags) : static_cast<nghttp3_ssize>(NGHTTP3_ERR_CALLBACK_FAILURE);
    }};
    nghttp3_conn_submit_response(connection_.h3(), id_, headers.data(), headers.size(), &reader);
    connection_.schedule();
}

void QuicStream::reply(int status, std::string_view content_type, std::string_view body) {
    if (responded_ || gone_) {
        return;
    }
    if (!body.empty()) {
        output_.emplace_back(body);
        buffered_ += body.size();
    }
    eof_ = true;
    std::string length = std::to_string(body.size());
    submit(status, content_type, &length);
    finish();
}

void QuicStream::open_stream(int status, std::string_view content_type) {
    if (!responded_ && !gone_) {
        submit(status, content_type, nullptr);
    }
}

void QuicStream::send(std::string_view data) {
    if (!responded_ || eof_ || gone_ || data.empty()) {
        return;
    }
    if (output_.size() > handed_ && output_.back().size() < coalesce_limit) {
        output_.back().append(data);
    } else {
        output_.emplace_back(data);
    }
    buffered_ += data.size();
    connection_.resume(*this);
}

void QuicStream::close_stream() {
    if (!responded_ || eof_ || gone_) {
        return;
    }
    eof_ = true;
    connection_.resume(*this);
    finish();
}

void QuicStream::finish() {
    waiting_drain_ = false;
    if (session_) {
        connection_.server().retire(std::move(session_));
    }
}

nghttp3_ssize QuicStream::read(nghttp3_vec *vec, std::size_t count, std::uint32_t *flags) {
    std::size_t filled = 0;
    while (handed_ < output_.size() && filled < count) {
        std::string &chunk = output_[handed_++];
        vec[filled].base = reinterpret_cast<std::uint8_t *>(chunk.data());
        vec[filled].len = chunk.size();
        ++filled;
    }
    if (handed_ == output_.size() && eof_) {
        *flags |= NGHTTP3_DATA_FLAG_EOF;
    } else if (filled == 0) {
        return NGHTTP3_ERR_WOULDBLOCK;
    }
    return static_cast<nghttp3_ssize>(filled);
}

void QuicStream::acked(std::uint64_t length) {
    acked_front_ += length;
    while (handed_ > 0 && !output_.empty() && acked_front_ >= output_.front().size()) {
        acked_front_ -= output_.front().size();
        buffered_ -= output_.front().size();
        output_.pop_front();
        --handed_;
    }
    if (waiting_drain_ && buffered_ < low_watermark && session_) {
        waiting_drain_ = false;
        session_->on_drain();
    }
}

}  // namespace gateway
