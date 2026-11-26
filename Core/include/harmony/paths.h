#ifndef HARMONY_PATHS_H
#define HARMONY_PATHS_H

// Where the harness keeps what lives outside the repository: keys, model config,
// the SI task store. Ported from ai-harness Auth.kira / TaskStore.kira.
//
//   ~/.harmony            harmony_directory()   keys and per-machine state
//   ~/.harmony/si         si_dir()              the SI store (HARMONY_SI_DIR overrides)
//   ~/.harmony/si/models.toml  si_models_path() which model plays each role
//   ~/.harmony/auth.toml  auth_path()           provider keys

#include <optional>
#include <string>

namespace harmony {

// `~/.harmony` on POSIX (from $HOME), else `.harmony`.
std::string harmony_directory();

// `HARMONY_SI_DIR` when set, else `~/.harmony/si`.
std::string si_dir();

std::string si_models_path();
std::string auth_path();

// The whole of a text file, or nothing when it cannot be read. A missing config
// file is an ordinary outcome the caller falls back from, never an error.
std::optional<std::string> read_text_file(const std::string &path);

}  // namespace harmony

#endif
