// Requests to OpenCode's Zen and Go endpoints, shaped like OpenCode's own
// client sends them.
#ifndef HARMONY_GATEWAY_OPENCODE_H
#define HARMONY_GATEWAY_OPENCODE_H

#include <string_view>

#include "config.h"
#include "json.h"
#include "upstream.h"

namespace gateway {

void opencode_client(Protocol protocol, Element root, std::string_view model, Outbound &out);

}  // namespace gateway

#endif
