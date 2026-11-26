import HarmonyClient
import HarmonyCore
import SwiftUI

/// The memory pages list on the Memory screen. Pages hold the detailed notes
/// the model groups by topic; the profile links them as `[[id]]`.
///
/// The screen owns the "all pages" sheet and the deletes: a modifier on a
/// `Section` lands on its rows, and a sheet on a row closes when the row is
/// redrawn.
struct MemoryPagesSection: View {
  let model: MemoryModel
  /// Pages swiped away, for the screen to delete.
  @Binding var deleting: [MemoryPageRecord]
  @Binding var showingAll: Bool

  /// Up to this many pages show as rows to open; more show as a preview
  /// cut through the fourth, with "View more" for the whole list.
  private static let listed = 3

  var body: some View {
    Section {
      if model.pages.isEmpty {
        Text("No pages yet. When a topic holds a lot of detail, Harmony groups it into a page here.")
          .font(.callout)
          .foregroundStyle(.secondary)
      } else if model.pages.count <= Self.listed {
        ForEach(model.pages) { page in
          MemoryPageLink(model: model, page: page)
        }
        .onDelete { offsets in
          deleting = offsets.map { model.pages[$0] }
        }
      } else {
        ClampedContent(
          limit: 6 + MemoryPagePreviewRow.height * 3.5,
          insets: EdgeInsets(top: 6, leading: 20, bottom: 12, trailing: 20), onMore: { showingAll = true }
        ) {
          VStack(spacing: 0) {
            ForEach(model.pages.prefix(Self.listed + 1)) { page in
              MemoryPagePreviewRow(page: page)
            }
          }
        }
        .listRowInsets(EdgeInsets())
      }
    } header: {
      Text("Pages (\(model.pages.count))")
    }
  }
}
