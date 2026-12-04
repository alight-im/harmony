#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR
import HSRVersionControlAdapters

// Git's HSR plugin: plain git repositories' code review adapter, through
// `git` in the Work folder (docs/REVIEW.md, Git).
HSRVersionControlPlugin.run(GitReviewAdapter(runner: HSRProcessCommandRunner())) { request in
  switch request.operation {
  case "sync":
    return try HSRWire.encode(HSRProcess.run("git", ["pull", "--ff-only"]))
  default:
    throw HSRToolError.unsupported(app: "Git", operation: request.operation)
  }
}
