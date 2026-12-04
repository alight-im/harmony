import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// One document in the Library's Files list, as the Files app lists them:
/// its type icon, its name, then its size and when it was added. A tap
/// previews it; a long press offers Find in Chat.
struct LibraryFileRow: View {
  let item: FileRecord
  let onOpen: () -> Void
  let onFindInChat: () -> Void

  var body: some View {
    Button(action: onOpen) {
      HStack(spacing: 12) {
        Image(systemName: item.libraryIcon)
          .font(.title2)
          .foregroundStyle(item.isPDF ? Color.red : Color.alightAccent)
          .frame(width: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(item.filename)
            .lineLimit(2)
            .foregroundStyle(.primary)
          Text(detail)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .padding(.vertical, 2)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .contextMenu {
      if item.conversation != nil {
        Button("Find in Chat", systemImage: "bubble.left.and.text.bubble.right", action: onFindInChat)
      }
    }
  }

  /// `1.2 MB · Yesterday`.
  private var detail: String {
    let size = ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
    let added = DateFormattingService().relative(Date(milliseconds: item.created))
    return "\(size) · \(added)"
  }
}
