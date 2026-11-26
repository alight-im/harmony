#include "tls.h"

#include <ngtcp2/ngtcp2_crypto_ossl.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/pem.h>
#include <openssl/rand.h>
#include <openssl/x509v3.h>
#include <sys/stat.h>

#include <cstdio>
#include <functional>
#include <mutex>

namespace gateway {
namespace {

std::string last_error() {
    char buffer[256];
    ERR_error_string_n(ERR_get_error(), buffer, sizeof(buffer));
    return buffer;
}

bool exists(const std::string &path) {
    struct stat info;
    return ::stat(path.c_str(), &info) == 0;
}

bool write_pem(const std::string &path, bool secret, const std::function<int(FILE *)> &write) {
    FILE *file = std::fopen(path.c_str(), "w");
    if (!file) {
        return false;
    }
    if (secret) {
        ::chmod(path.c_str(), 0600);
    }
    bool ok = write(file) == 1;
    std::fclose(file);
    return ok;
}

int select_h3(SSL *, const unsigned char **out, unsigned char *out_length, const unsigned char *in,
              unsigned int in_length, void *) {
    for (unsigned int index = 0; index < in_length; index += in[index] + 1u) {
        if (in[index] == 2 && index + 3 <= in_length && in[index + 1] == 'h' && in[index + 2] == '3') {
            *out = in + index + 1;
            *out_length = 2;
            return SSL_TLSEXT_ERR_OK;
        }
    }
    return SSL_TLSEXT_ERR_ALERT_FATAL;
}

}  // namespace

bool ensure_certificate(const std::string &cert_path, const std::string &key_path, std::string &error) {
    if (exists(cert_path) && exists(key_path)) {
        return true;
    }
    EVP_PKEY *key = EVP_EC_gen("P-256");
    X509 *cert = X509_new();
    bool ok = key && cert;
    if (ok) {
        unsigned char serial[16];
        RAND_bytes(serial, sizeof(serial));
        serial[0] &= 0x7f;
        BIGNUM *number = BN_bin2bn(serial, sizeof(serial), nullptr);
        BN_to_ASN1_INTEGER(number, X509_get_serialNumber(cert));
        BN_free(number);
        X509_set_version(cert, 2);
        X509_gmtime_adj(X509_getm_notBefore(cert), -3600);
        X509_gmtime_adj(X509_getm_notAfter(cert), 10L * 365 * 24 * 3600);
        X509_set_pubkey(cert, key);
        X509_NAME *name = X509_get_subject_name(cert);
        X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC,
                                   reinterpret_cast<const unsigned char *>("harmony-gateway"), -1, -1, 0);
        X509_set_issuer_name(cert, name);
        X509V3_CTX context;
        X509V3_set_ctx_nodb(&context);
        X509V3_set_ctx(&context, cert, cert, nullptr, nullptr, 0);
        for (auto [nid, value] : {std::pair{NID_subject_alt_name, "DNS:localhost,IP:127.0.0.1,IP:::1"},
                                  std::pair{NID_basic_constraints, "critical,CA:TRUE"},
                                  std::pair{NID_key_usage, "critical,digitalSignature,keyCertSign"},
                                  std::pair{NID_ext_key_usage, "serverAuth"}}) {
            X509_EXTENSION *extension = X509V3_EXT_conf_nid(nullptr, &context, nid, value);
            ok = ok && extension && X509_add_ext(cert, extension, -1) == 1;
            X509_EXTENSION_free(extension);
        }
        ok = ok && X509_sign(cert, key, EVP_sha256()) > 0;
        ok = ok && write_pem(key_path, true, [&](FILE *file) {
                 return PEM_write_PrivateKey(file, key, nullptr, nullptr, 0, nullptr, nullptr);
             });
        ok = ok && write_pem(cert_path, false, [&](FILE *file) { return PEM_write_X509(file, cert); });
    }
    if (!ok) {
        error = "cannot create a TLS certificate: " + last_error();
    }
    X509_free(cert);
    EVP_PKEY_free(key);
    return ok;
}

SSL_CTX *quic_tls_context(const std::string &cert_path, const std::string &key_path, std::string &error) {
    static std::once_flag once;
    std::call_once(once, [] { ngtcp2_crypto_ossl_init(); });
    SSL_CTX *context = SSL_CTX_new(TLS_server_method());
    if (!context) {
        error = last_error();
        return nullptr;
    }
    SSL_CTX_set_min_proto_version(context, TLS1_3_VERSION);
    SSL_CTX_set_max_proto_version(context, TLS1_3_VERSION);
    SSL_CTX_set_options(context, SSL_OP_NO_ANTI_REPLAY | SSL_OP_NO_TICKET);
    SSL_CTX_set_alpn_select_cb(context, select_h3, nullptr);
    if (SSL_CTX_use_certificate_chain_file(context, cert_path.c_str()) != 1 ||
        SSL_CTX_use_PrivateKey_file(context, key_path.c_str(), SSL_FILETYPE_PEM) != 1 ||
        SSL_CTX_check_private_key(context) != 1) {
        error = "cannot load " + cert_path + ": " + last_error();
        SSL_CTX_free(context);
        return nullptr;
    }
    return context;
}

}  // namespace gateway
