// TLS for the HTTP/3 listener. QUIC cannot run without it, so when no
// certificate is configured the gateway makes a self-signed one for
// localhost, kept next to its config; local clients pin that file.
#ifndef HARMONY_GATEWAY_TLS_H
#define HARMONY_GATEWAY_TLS_H

#include <openssl/ssl.h>

#include <string>

namespace gateway {

// Creates the certificate and key at the given paths unless both exist.
bool ensure_certificate(const std::string &cert_path, const std::string &key_path, std::string &error);

// A TLS 1.3 server context offering the "h3" ALPN, or null with `error` set.
SSL_CTX *quic_tls_context(const std::string &cert_path, const std::string &key_path, std::string &error);

}  // namespace gateway

#endif
