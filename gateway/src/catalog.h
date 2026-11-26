// The models every provider offers, fetched from the providers themselves and
// shared by all workers, and the routing of a requested model to providers.
#ifndef HARMONY_GATEWAY_CATALOG_H
#define HARMONY_GATEWAY_CATALOG_H

#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <string_view>
#include <vector>

#include "keys.h"
#include "upstream.h"

namespace gateway {

struct ModelEntry {
    std::string provider;
    std::string model;
    std::int64_t max_output = 0;
    Reasoning reasoning;
};

class Catalog {
public:
    bool fresh(std::int64_t now) const;
    std::vector<ModelEntry> models() const;
    void store(std::vector<ModelEntry> models);
    bool lists(std::string_view provider, std::string_view model) const;
    // The model's largest output, matching an alias to its dated snapshot.
    std::int64_t max_output(std::string_view provider, std::string_view model) const;
    Reasoning reasoning(std::string_view provider, std::string_view model) const;

private:
    mutable std::mutex mutex_;
    std::vector<ModelEntry> models_;
    std::int64_t fetched_at_ = 0;
};

// Asks every provider for its models and stores the answer; `done` runs on
// the loop when all have answered.
void load_catalog(Upstream &upstream, const Registry &registry, Catalog &catalog, std::function<void()> done);

// The JSON body of GET /v1/models.
std::string catalog_json(const std::vector<ModelEntry> &models);

struct Target {
    const Provider *provider;
    std::string model;
};

// Where a model can be served, best first. "provider:model" names one
// provider; a bare name is matched by family, then against the catalog.
std::vector<Target> resolve(const Registry &registry, const Catalog &catalog, std::string_view model);

}  // namespace gateway

#endif
