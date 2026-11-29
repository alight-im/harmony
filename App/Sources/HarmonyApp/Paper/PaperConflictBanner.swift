import Foundation
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The banners of a page that changed elsewhere while it had unsaved edits,
/// was deleted, or whose save failed (PAPER.md, A page), in the app's one
/// banner system (``SwiftUI/View/stateBanner(_:systemImage:actions:)``), never
/// drawn over the page. Draws nothing itself.
struct PaperConflictBanner: View {
  let document: PaperDocument

  var body: some View {
    Color.clear
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
      .stateBanner(
        document.conflict != nil ? "This page changed elsewhere." : nil,
        systemImage: "arrow.triangle.branch",
        actions: [
          ToastAction("Show Theirs", perform: document.showTheirs),
          ToastAction("Keep Mine", isPrimary: true, perform: document.keepMine),
        ]
      )
      .stateBanner(document.isDeleted ? "This page was deleted." : nil, systemImage: "trash")
      .errorBanner(document.failure.map { "Couldn't save the page: \($0)" })
  }
}
