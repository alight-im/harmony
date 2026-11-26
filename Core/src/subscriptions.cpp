#include "subscriptions.h"

#include <openssl/bn.h>
#include <openssl/ecdsa.h>
#include <openssl/evp.h>
#include <openssl/objects.h>
#include <openssl/x509.h>
#include <openssl/x509_vfy.h>

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <memory>
#include <sstream>
#include <vector>

#include "accounts.h"
#include "harmony/encoding.h"

namespace harmony {

using nlohmann::json;

namespace {

// SHA-256 of Apple Root CA - G3, from apple.com/certificateauthority.
constexpr const char *apple_root_g3 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
// Apple marks the certificates that sign App Store data with these.
constexpr const char *leaf_marker = "1.2.840.113635.100.6.11.1";
constexpr const char *intermediate_marker = "1.2.840.113635.100.6.2.1";

struct CertDeleter {
    void operator()(X509 *cert) const { X509_free(cert); }
};
using Cert = std::unique_ptr<X509, CertDeleter>;

std::optional<std::string> base64url(std::string text) {
    for (char &c : text) {
        c = c == '-' ? '+' : c == '_' ? '/' : c;
    }
    while (text.size() % 4 != 0) {
        text += '=';
    }
    return base64_decode(text);
}

Cert certificate(const std::string &base64) {
    std::optional<std::string> der = base64_decode(base64);
    if (!der) {
        return nullptr;
    }
    const unsigned char *bytes = reinterpret_cast<const unsigned char *>(der->data());
    return Cert(d2i_X509(nullptr, &bytes, static_cast<long>(der->size())));
}

std::string fingerprint(X509 *cert) {
    unsigned char digest[EVP_MAX_MD_SIZE];
    unsigned int size = 0;
    X509_digest(cert, EVP_sha256(), digest, &size);
    return hex_encode(std::string(reinterpret_cast<char *>(digest), size));
}

bool marked(X509 *cert, const char *oid) {
    ASN1_OBJECT *object = OBJ_txt2obj(oid, 1);
    bool found = object && X509_get_ext_by_OBJ(cert, object, -1) >= 0;
    ASN1_OBJECT_free(object);
    return found;
}

bool chain_holds(X509 *leaf, X509 *intermediate, X509 *root) {
    X509_STORE *trusted = X509_STORE_new();
    X509_STORE_CTX *context = X509_STORE_CTX_new();
    STACK_OF(X509) *untrusted = sk_X509_new_null();
    bool ok = trusted && context && untrusted && X509_STORE_add_cert(trusted, root) == 1 &&
              sk_X509_push(untrusted, intermediate) > 0 &&
              X509_STORE_CTX_init(context, trusted, leaf, untrusted) == 1 && X509_verify_cert(context) == 1;
    sk_X509_free(untrusted);
    X509_STORE_CTX_free(context);
    X509_STORE_free(trusted);
    return ok;
}

// ES256 signs with r and s side by side; OpenSSL checks their DER form.
bool es256_holds(X509 *leaf, const std::string &data, const std::string &signature) {
    if (signature.size() != 64) {
        return false;
    }
    const auto *raw = reinterpret_cast<const unsigned char *>(signature.data());
    ECDSA_SIG *sig = ECDSA_SIG_new();
    BIGNUM *r = BN_bin2bn(raw, 32, nullptr);
    BIGNUM *s = BN_bin2bn(raw + 32, 32, nullptr);
    if (!sig || !r || !s || ECDSA_SIG_set0(sig, r, s) != 1) {
        ECDSA_SIG_free(sig);
        BN_free(r);
        BN_free(s);
        return false;
    }
    unsigned char *der = nullptr;
    int length = i2d_ECDSA_SIG(sig, &der);
    ECDSA_SIG_free(sig);
    EVP_MD_CTX *context = EVP_MD_CTX_new();
    bool ok = length > 0 && context &&
              EVP_DigestVerifyInit(context, nullptr, EVP_sha256(), nullptr, X509_get0_pubkey(leaf)) == 1 &&
              EVP_DigestVerify(context, der, static_cast<std::size_t>(length),
                               reinterpret_cast<const unsigned char *>(data.data()), data.size()) == 1;
    EVP_MD_CTX_free(context);
    OPENSSL_free(der);
    return ok;
}

std::vector<std::string> bundle_ids() {
    const char *set = std::getenv("HARMONY_APPLE_BUNDLE_IDS");
    std::stringstream list(set && *set ? set : "ai.sunday.SundayAI,ai.sunday.SundayAI.mac");
    std::vector<std::string> ids;
    for (std::string id; std::getline(list, id, ',');) {
        ids.push_back(id);
    }
    return ids;
}

// Xcode signs test purchases with a certificate of its own. Anyone can make
// one, so they count only on a server set up for testing.
bool xcode_testing() {
    const char *flag = std::getenv("HARMONY_APPLE_XCODE_TESTING");
    return flag && std::string(flag) == "1";
}

}  // namespace

std::optional<json> apple_signed_payload(const std::string &jws, std::string &error) {
    std::size_t first = jws.find('.');
    std::size_t second = first == std::string::npos ? first : jws.find('.', first + 1);
    if (second == std::string::npos) {
        error = "not a signed App Store payload";
        return std::nullopt;
    }
    std::optional<std::string> header_text = base64url(jws.substr(0, first));
    std::optional<std::string> payload_text = base64url(jws.substr(first + 1, second - first - 1));
    std::optional<std::string> signature = base64url(jws.substr(second + 1));
    json header = header_text ? json::parse(*header_text, nullptr, false) : json();
    json payload = payload_text ? json::parse(*payload_text, nullptr, false) : json();
    if (!signature || !header.is_object() || !payload.is_object() || header.value("alg", "") != "ES256") {
        error = "the App Store payload is malformed";
        return std::nullopt;
    }
    json chain = header.value("x5c", json::array());
    if (xcode_testing() && payload.value("environment", "") == "Xcode" && chain.is_array() && chain.size() == 1 &&
        chain[0].is_string()) {
        Cert local = certificate(chain[0]);
        if (!local || !es256_holds(local.get(), jws.substr(0, second), *signature)) {
            error = "the Xcode test payload's signature does not hold";
            return std::nullopt;
        }
        return payload;
    }
    if (!chain.is_array() || chain.size() != 3 || !chain[0].is_string() || !chain[1].is_string() ||
        !chain[2].is_string()) {
        error = "the App Store payload has no certificate chain";
        return std::nullopt;
    }
    Cert leaf = certificate(chain[0]);
    Cert intermediate = certificate(chain[1]);
    Cert root = certificate(chain[2]);
    if (!leaf || !intermediate || !root || fingerprint(root.get()) != apple_root_g3 ||
        !marked(leaf.get(), leaf_marker) || !marked(intermediate.get(), intermediate_marker) ||
        !chain_holds(leaf.get(), intermediate.get(), root.get())) {
        error = "the App Store payload is not signed by Apple";
        return std::nullopt;
    }
    if (!es256_holds(leaf.get(), jws.substr(0, second), *signature)) {
        error = "the App Store payload's signature does not hold";
        return std::nullopt;
    }
    return payload;
}

std::string tier_of_product(const std::string &product) {
    std::size_t last = product.rfind('.');
    std::size_t before = last == std::string::npos || last == 0 ? std::string::npos : product.rfind('.', last - 1);
    if (before == std::string::npos) {
        return "";
    }
    std::string tier = product.substr(before + 1, last - before - 1);
    return tier == "pro" || tier == "max5x" || tier == "max10x" ? tier : "";
}

std::string Accounts::paid_tier(const std::string &user) const {
    std::optional<Kten> paid = store_.setting("subscription." + user);
    if (!paid || paid->int_or("revoked") > 0 || paid->int_or("expires") <= store_now()) {
        return "";
    }
    return paid->text_or("tier");
}

std::string Accounts::apple_token(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (std::optional<Kten> saved = store_.setting("apple_token." + user)) {
        return saved->text_or("token");
    }
    std::string token = store_new_id();
    store_.set_setting("apple_token." + user, Kten::object("AppleToken").set("token", token));
    store_.set_setting("apple_user." + token, Kten::object("AppleUser").set("user", user));
    return token;
}

bool Accounts::apply_apple(const json &transaction, const std::string &user, std::string &error) {
    std::string bundle = transaction.value("bundleId", "");
    std::vector<std::string> ids = bundle_ids();
    if (std::find(ids.begin(), ids.end(), bundle) == ids.end()) {
        error = "the purchase is for another app";
        return false;
    }
    std::string product = transaction.value("productId", "");
    std::string tier = tier_of_product(product);
    std::string original = transaction.value("originalTransactionId", "");
    if (tier.empty() || original.empty()) {
        error = "the purchase is not a Harmony plan";
        return false;
    }
    std::lock_guard<std::mutex> lock(mutex_);
    std::string owner;
    std::string token = transaction.value("appAccountToken", "");
    for (char &c : token) {
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    if (std::optional<Kten> named = token.empty() ? std::nullopt : store_.setting("apple_user." + token)) {
        owner = named->text_or("user");
    } else if (std::optional<Kten> linked = store_.setting("apple_original." + original)) {
        owner = linked->text_or("user");
    } else {
        owner = user;
    }
    if (owner.empty() || (!user.empty() && owner != user)) {
        error = owner.empty() ? "the purchase names no account" : "the purchase belongs to another account";
        return false;
    }
    std::int64_t expires = transaction.value("expiresDate", std::int64_t{0});
    std::int64_t revoked = transaction.value("revocationDate", std::int64_t{0});
    std::optional<Kten> current = store_.setting("subscription." + owner);
    if (current && current->text_or("original") != original && current->int_or("expires") > expires &&
        current->int_or("revoked") == 0) {
        return true;
    }
    store_.set_setting("apple_original." + original, Kten::object("AppleUser").set("user", owner));
    store_.set_setting("subscription." + owner, Kten::object("Subscription")
                                                     .set("source", "apple")
                                                     .set("tier", tier)
                                                     .set("product", product)
                                                     .set("original", original)
                                                     .set("expires", expires)
                                                     .set("revoked", revoked)
                                                     .set("environment", transaction.value("environment", "")));
    return true;
}

bool Accounts::is_blocked(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    std::optional<State> state = load(user);
    return state && state->blocked;
}

void Accounts::forget(const std::string &user) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (std::optional<Kten> token = store_.setting("apple_token." + user)) {
        store_.remove_setting("apple_user." + token->text_or("token"));
    }
    for (const auto &[key, value] : store_.settings_with_prefix("apple_original.")) {
        if (value.text_or("user") == user) {
            store_.remove_setting(key);
        }
    }
    for (const char *prefix : {"account.", "usage.", "subscription.", "apple_token."}) {
        store_.remove_setting(prefix + user);
    }
}

json Accounts::subscription(const std::string &user) {
    std::optional<Kten> paid = store_.setting("subscription." + user);
    if (!paid) {
        return nullptr;
    }
    return {{"source", paid->text_or("source")},
            {"tier", paid->text_or("tier")},
            {"product", paid->text_or("product")},
            {"expiresAt", paid->int_or("expires")},
            {"active", !paid_tier(user).empty()}};
}

}  // namespace harmony
