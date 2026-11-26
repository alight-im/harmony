import SwiftUI

/// A shelf's gray title. With an action it ends in a chevron and opens the
/// whole shelf: "Installed ›", "Popular ›".
struct AppsShelfTitle: View {
  let title: String
  var action: (() -> Void)?

  var body: some View {
    if let action {
      label(chevron: true)
        .appsTapTarget(title, action: action)
    } else {
      label(chevron: false)
    }
  }

  private func label(chevron: Bool) -> some View {
    HStack(spacing: 6) {
      Text(title)
      if chevron {
        Image(systemName: "chevron.right")
          .font(.system(size: 15, weight: .semibold))
      }
    }
    .font(AppsStyle.shelfTitle)
    .foregroundStyle(.secondary)
    .contentShape(Rectangle())
    .accessibilityAddTraits(.isHeader)
  }
}
