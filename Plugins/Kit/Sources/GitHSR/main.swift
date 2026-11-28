import Foundation
import HarmonyHSR
import HSRVersionControlAdapters

// Git's HSR plugin: plain git repositories' code review adapter, through
// `git` in the Work folder (docs/REVIEW.md, Git). It has no operations of
// its own.
HSRVersionControlPlugin.run(GitReviewAdapter(runner: HSRProcessCommandRunner())) { request in
  throw HSRToolError.unsupported(app: "Git", operation: request.operation)
}
