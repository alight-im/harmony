// The patch format GPT models are trained to write (V4A, from OpenAI's Codex):
// a `*** Begin Patch` envelope of Add, Delete and Update file sections, each
// update made of `@@` hunks located by their context lines. This is a port of
// Codex's codex-rs/apply-patch (parser.rs, streaming_parser.rs,
// seek_sequence.rs and file_update.rs in its default NormalizeToLf mode), with
// the same leniency, matching passes and messages.
#ifndef HARMONY_APPLY_PATCH_H
#define HARMONY_APPLY_PATCH_H

#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace harmony {

// How a patch reaches the files it changes. `read` answers nullopt and sets
// `error` for a file that cannot be read; `write` and `remove` answer an
// error, empty on success. `resolve` gives the full path a message names.
struct PatchFiles {
    std::function<std::optional<std::string>(const std::string &path, std::string &error)> read;
    std::function<std::string(const std::string &path, const std::string &contents)> write;
    std::function<std::string(const std::string &path)> remove;
    std::function<std::string(const std::string &path)> resolve;
};

struct PatchOutcome {
    bool ok = false;
    // On success, Codex's summary ("Success. Updated the following files:"
    // then A, M and D lines); on failure, the message Codex answers the model
    // with ("apply_patch verification failed: ...").
    std::string report;
};

// Like Codex, parses the patch and works out every file's new contents first,
// then writes, so a patch that does not parse or match changes nothing.
PatchOutcome apply_patch_text(const std::string &patch, const PatchFiles &files);

// The paths a patch names, in order.
std::vector<std::string> patch_paths(const std::string &patch);

}  // namespace harmony

#endif
