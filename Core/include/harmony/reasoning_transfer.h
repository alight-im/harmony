#ifndef HARMONY_REASONING_TRANSFER_H
#define HARMONY_REASONING_TRANSFER_H

#include <string>

#include "harmony/message.h"

namespace harmony {

// Whether the model can receive full reasoning as plain text in a prior
// assistant message. API routes that require provider signatures are excluded.
bool model_accepts_plain_reasoning(const std::string &provider, const std::string &model);

// Prepare one stored message for the selected model. Signed reasoning is kept
// only for the same model and the API that issued its signature.
Message reasoning_for_model(const Message &message, const std::string &source_model,
                            const std::string &target_provider, const std::string &target_model);

}  // namespace harmony

#endif
