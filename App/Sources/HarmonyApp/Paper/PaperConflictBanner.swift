import Foundation
import HarmonyCore
import SwiftUI

/// The glass banner over a page that changed elsewhere while it had unsaved
/// edits, or whose save failed (PAPER.md, A page).
struct PaperConflictBanner: View {
  let document: PaperDocument

  var body: some View {
    Group {
      if document.conflict != nil {
        banner("This page changed elsewhere.", systemImage: "arrow.triangle.branch") {
          Button("Show Theirs", action: document.showTheirs)
          Button("Keep Mine", action: document.keepMine).fontWeight(.semibold)
        }
      } else if document.isDeleted {
        banner("This page was deleted.", systemImage: "trash") { EmptyView() }
      } else if let failure = document.failure {
        banner("Saving failed: \(failure)", systemImage: "exclamationmark.triangle") {
          Button("Dismiss", action: document.dismissFailure)
        }
      }
    }
    .padding(.horizontal, 12)
    .padding(.top, 8)
    .animation(.snappy, value: document.conflict?.version)
  }

  private func banner(
    _ message: String, systemImage: String, @ViewBuilder actions: () -> some View
  ) -> some View {
    HStack(spacing: 10) {
      Image(systemName: systemImage)
      Text(message).font(.subheadline).lineLimit(3)
      Spacer(minLength: 8)
      actions().buttonStyle(.borderless)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 12)
    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .transition(.move(edge: .top).combined(with: .opacity))
  }
}
