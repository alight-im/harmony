// How much of each subscription is used: Claude's from the rate limit headers
// of its answers (probed with a one-token call when none are recent), ChatGPT's
// from the usage endpoint the Codex CLI polls.
#ifndef HARMONY_GATEWAY_QUOTA_H
#define HARMONY_GATEWAY_QUOTA_H

#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include <string>

#include "keys.h"
#include "upstream.h"

namespace gateway {

class UsageCache {
public:
    bool get(const std::string &key, std::int64_t now, std::string &json) const;
    void put(const std::string &key, std::string json);

private:
    mutable std::mutex mutex_;
    std::map<std::string, std::pair<std::int64_t, std::string>> entries_;
};

using JsonDone = std::function<void(std::string json)>;

// The body of GET /v1/quota.
void claude_quota(Upstream &upstream, const Registry &registry, bool force, JsonDone done);
// The body of GET /v1/codex-usage.
void codex_usage(Upstream &upstream, const Registry &registry, UsageCache &cache, bool force, JsonDone done);

}  // namespace gateway

#endif
