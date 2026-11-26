// App Store subscriptions: checking what Apple signed.

#ifndef HARMONY_SUBSCRIPTIONS_H
#define HARMONY_SUBSCRIPTIONS_H

#include <optional>
#include <string>

#include "third_party/nlohmann/json.hpp"

namespace harmony {

// The payload of a JWS the App Store signed (a transaction, renewal info or
// server notification), once its certificate chain leads to Apple Root CA -
// G3 and its signature holds. Nullopt with `error` otherwise.
std::optional<nlohmann::json> apple_signed_payload(const std::string &jws, std::string &error);

// The tier an App Store product pays for, from its id
// ("<bundle id>.<tier>.monthly"), or empty.
std::string tier_of_product(const std::string &product);

}  // namespace harmony

#endif
