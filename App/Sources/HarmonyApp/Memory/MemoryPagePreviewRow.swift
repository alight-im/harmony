import HarmonyCore
import SwiftUI

/// A memory page's title and one-line summary at a fixed height, for the
/// preview of the pages on the Memory screen.
struct MemoryPagePreviewRow: View {
  let page: MemoryPageRecord

  /// Every preview row's height, so the preview can cut one in half.
  static let height: CGFloat = 58

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(page.title).font(.callout.weight(.medium)).lineLimit(1)
      if !page.summary.isEmpty {
        Text(page.summary)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .leading)
  }
}
