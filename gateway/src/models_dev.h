// What models.dev says each model accepts for reasoning. It covers the
// providers whose model lists say nothing about it.
#ifndef HARMONY_GATEWAY_MODELS_DEV_H
#define HARMONY_GATEWAY_MODELS_DEV_H

#include <cstdint>
#include <optional>
#include <string_view>
#include <vector>

#include "catalog.h"
#include "keys.h"

namespace gateway {

constexpr const char *models_dev_url = "https://models.dev/api.json";

// Whether the last read is old enough to fetch again.
bool models_dev_stale(std::int64_t now);

// Reads the body of models_dev_url.
void read_models_dev(std::string_view body);

// The API models.dev says a model speaks, when it names one.
std::optional<Protocol> models_dev_protocol(const ProviderSpec &spec, std::string_view model);

// Sets the reasoning of each model whose provider takes an effort but does
// not list its own levels.
void apply_models_dev(const Registry &registry, std::vector<ModelEntry> &models);

}  // namespace gateway

#endif
