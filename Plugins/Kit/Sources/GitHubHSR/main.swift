#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR
import HSRVersionControlAdapters

// GitHub's HSR plugin: GitHub pull requests' code review adapter, through the
// computer's `gh` (docs/REVIEW.md, GitHub). It has no operations of its own.
HSRVersionControlPlugin.run(GitHubReviewAdapter(runner: HSRProcessCommandRunner(), ledger: HSRAppDataPublishLedger())) {
  request in
  throw HSRToolError.unsupported(app: "GitHub", operation: request.operation)
}
