#ifndef HARMONY_CLERK_H
#define HARMONY_CLERK_H

// Checks Clerk session tokens: RS256 JWTs signed with a key from the
// instance's JWKS, issued by its Frontend API.

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>

namespace harmony {

class ClerkVerifier {
public:
    // The issuer a publishable key ("pk_test_..." or "pk_live_...") names, as
    // https://<frontend api>, or empty when the key does not parse.
    static std::string issuer_from_key(const std::string &publishable_key);

    explicit ClerkVerifier(std::string issuer);
    ~ClerkVerifier();

    bool enabled() const { return !issuer_.empty(); }
    // The user id a valid, current token names, or empty.
    std::string verify(const std::string &token);

private:
    struct Key;
    std::shared_ptr<Key> key(const std::string &kid);
    void fetch_keys();

    std::string issuer_;
    std::mutex mutex_;
    std::map<std::string, std::shared_ptr<Key>> keys_;
    std::int64_t fetched_at_ = 0;
};

}  // namespace harmony

#endif
