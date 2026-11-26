#ifndef HARMONY_MODEL_ROLES_H
#define HARMONY_MODEL_ROLES_H

// Which model plays each functional role.
//
// The model choices live in ONE place behind config (SI.md §2.5), so swapping a
// role's model is a config change, never a code change. A model is named by its
// provider string; the router only chooses the name, and the gateway turns a
// name into a call. Ported from ai-harness ModelRoles.kira.

#include <string>

namespace harmony {

// A position in the SI hierarchy (SI.md §2.2).
enum class SiRole {
    TopOrch,
    LowOrch,
    Adversarial,
    Worker,
    Verifier,
};

struct SiModelRoles {
    // The worker carries ~80% of spend, so its default is a free model -- the
    // same one the base harness answers as.
    std::string worker = "nvidia/nemotron-3-super-120b-a12b:free";
    std::string orchestrator = "nvidia/nemotron-3-super-120b-a12b:free";
    std::string adversarial = "nvidia/nemotron-3-super-120b-a12b:free";
    // The current default evaluator (SI.md §2.3).
    std::string evaluator = "Muse Spark 1.3 Free";
    std::string verifier = "nvidia/nemotron-3-super-120b-a12b:free";
};

// The model for a hierarchy role. The evaluator, a system function, is read
// straight off the struct, since it is not a position in the hierarchy.
// Compaction uses the account's background model.
std::string model_for_role(const SiModelRoles &roles, SiRole role);

// The roles as configured, from `si/models.toml` when present, else the
// defaults. An unknown key is ignored; a missing file leaves every default.
SiModelRoles load_model_roles();

}  // namespace harmony

#endif
