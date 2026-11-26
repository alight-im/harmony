// The grep tool's search, run on this machine with the ripgrep crates linked
// from core/search. The core calls it for local turns, and harmony-tunnel for
// turns routed to its computer.
#ifndef HARMONY_SEARCH_H
#define HARMONY_SEARCH_H

#include <string>

namespace harmony {

// Searches with the grep tool's arguments (JSON), resolving `path` from the
// turn's folder. Answers JSON: {"output": "..."} or {"error": "..."}.
std::string search_files(const std::string &args);

}  // namespace harmony

#endif
