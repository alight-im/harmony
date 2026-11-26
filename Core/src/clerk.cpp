#include "harmony/clerk.h"

#include <openssl/bn.h>
#include <openssl/core_names.h>
#include <openssl/evp.h>
#include <openssl/param_build.h>

#include <cctype>
#include <ctime>
#include <iostream>
#include <optional>
#include <vector>

#include "gateway_http.h"
#include "harmony/encoding.h"
#include "third_party/nlohmann/json.hpp"

namespace harmony {

using nlohmann::json;

namespace {

// Clock drift allowed between Clerk and this machine.
constexpr std::int64_t leeway_seconds = 10;
// An unknown key id refetches the JWKS at most this often.
constexpr std::int64_t refetch_seconds = 60;

std::optional<std::string> base64url_decode(std::string text) {
    for (char &c : text) {
        if (c == '-') {
            c = '+';
        } else if (c == '_') {
            c = '/';
        }
    }
    while (text.size() % 4 != 0) {
        text += '=';
    }
    return base64_decode(text);
}

EVP_PKEY *rsa_key(const std::string &modulus, const std::string &exponent) {
    BIGNUM *n = BN_bin2bn(reinterpret_cast<const unsigned char *>(modulus.data()),
                          static_cast<int>(modulus.size()), nullptr);
    BIGNUM *e = BN_bin2bn(reinterpret_cast<const unsigned char *>(exponent.data()),
                          static_cast<int>(exponent.size()), nullptr);
    OSSL_PARAM_BLD *builder = OSSL_PARAM_BLD_new();
    OSSL_PARAM *params = nullptr;
    EVP_PKEY_CTX *context = nullptr;
    EVP_PKEY *key = nullptr;
    if (n && e && builder && OSSL_PARAM_BLD_push_BN(builder, OSSL_PKEY_PARAM_RSA_N, n) &&
        OSSL_PARAM_BLD_push_BN(builder, OSSL_PKEY_PARAM_RSA_E, e) &&
        (params = OSSL_PARAM_BLD_to_param(builder)) &&
        (context = EVP_PKEY_CTX_new_from_name(nullptr, "RSA", nullptr)) &&
        EVP_PKEY_fromdata_init(context) == 1) {
        if (EVP_PKEY_fromdata(context, &key, EVP_PKEY_PUBLIC_KEY, params) != 1) {
            key = nullptr;
        }
    }
    EVP_PKEY_CTX_free(context);
    OSSL_PARAM_free(params);
    OSSL_PARAM_BLD_free(builder);
    BN_free(n);
    BN_free(e);
    return key;
}

bool signed_by(EVP_PKEY *key, const std::string &data, const std::string &signature) {
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    bool ok = context && EVP_DigestVerifyInit(context, nullptr, EVP_sha256(), nullptr, key) == 1 &&
              EVP_DigestVerify(context, reinterpret_cast<const unsigned char *>(signature.data()),
                               signature.size(), reinterpret_cast<const unsigned char *>(data.data()),
                               data.size()) == 1;
    EVP_MD_CTX_free(context);
    return ok;
}

bool safe_user_id(const std::string &id) {
    if (id.empty() || id.size() > 64) {
        return false;
    }
    for (char c : id) {
        if (!std::isalnum(static_cast<unsigned char>(c)) && c != '_') {
            return false;
        }
    }
    return true;
}

}  // namespace

struct ClerkVerifier::Key {
    EVP_PKEY *key = nullptr;
    ~Key() { EVP_PKEY_free(key); }
};

std::string ClerkVerifier::issuer_from_key(const std::string &publishable_key) {
    for (const char *prefix : {"pk_test_", "pk_live_"}) {
        std::string head = prefix;
        if (publishable_key.rfind(head, 0) != 0) {
            continue;
        }
        std::optional<std::string> host = base64url_decode(publishable_key.substr(head.size()));
        if (!host || host->empty() || host->back() != '$') {
            return "";
        }
        host->pop_back();
        return "https://" + *host;
    }
    return "";
}

ClerkVerifier::ClerkVerifier(std::string issuer) : issuer_(std::move(issuer)) {}

ClerkVerifier::~ClerkVerifier() = default;

void ClerkVerifier::fetch_keys() {
    fetched_at_ = std::time(nullptr);
    HttpResult result = http_get(issuer_ + "/.well-known/jwks.json", {}, 15);
    json parsed = json::parse(result.body, nullptr, false);
    if (result.status != 200 || !parsed.is_object() || !parsed["keys"].is_array()) {
        std::cerr << "harmony-api: could not fetch Clerk keys from " << issuer_ << "\n";
        return;
    }
    for (const json &entry : parsed["keys"]) {
        if (!entry.is_object() || entry.value("kty", "") != "RSA") {
            continue;
        }
        std::optional<std::string> n = base64url_decode(entry.value("n", ""));
        std::optional<std::string> e = base64url_decode(entry.value("e", ""));
        if (!n || !e) {
            continue;
        }
        auto key = std::make_shared<Key>();
        key->key = rsa_key(*n, *e);
        if (key->key) {
            keys_[entry.value("kid", "")] = key;
        }
    }
}

std::shared_ptr<ClerkVerifier::Key> ClerkVerifier::key(const std::string &kid) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto found = keys_.find(kid);
    if (found == keys_.end() && std::time(nullptr) - fetched_at_ >= refetch_seconds) {
        fetch_keys();
        found = keys_.find(kid);
    }
    return found == keys_.end() ? nullptr : found->second;
}

std::string ClerkVerifier::verify(const std::string &token) {
    if (!enabled()) {
        return "";
    }
    std::size_t first = token.find('.');
    std::size_t second = first == std::string::npos ? first : token.find('.', first + 1);
    if (second == std::string::npos) {
        return "";
    }
    std::optional<std::string> header_text = base64url_decode(token.substr(0, first));
    std::optional<std::string> claims_text = base64url_decode(token.substr(first + 1, second - first - 1));
    std::optional<std::string> signature = base64url_decode(token.substr(second + 1));
    if (!header_text || !claims_text || !signature) {
        return "";
    }
    json header = json::parse(*header_text, nullptr, false);
    json claims = json::parse(*claims_text, nullptr, false);
    if (!header.is_object() || !claims.is_object() || header.value("alg", "") != "RS256") {
        return "";
    }
    std::shared_ptr<Key> signer = key(header.value("kid", ""));
    if (!signer || !signed_by(signer->key, token.substr(0, second), *signature)) {
        return "";
    }
    std::int64_t now = std::time(nullptr);
    if (!claims["exp"].is_number() || claims["exp"].get<std::int64_t>() + leeway_seconds < now) {
        return "";
    }
    if (claims["nbf"].is_number() && claims["nbf"].get<std::int64_t>() - leeway_seconds > now) {
        return "";
    }
    if (claims.value("iss", "") != issuer_ || claims.value("sts", "") == "pending") {
        return "";
    }
    std::string user = claims.value("sub", "");
    return safe_user_id(user) ? user : "";
}

}  // namespace harmony
