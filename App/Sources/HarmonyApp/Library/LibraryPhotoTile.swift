import HarmonyClient
import HarmonyCore
import SwiftUI

/// One picture in the Library's Photos grid, as Photos draws its grid: a
/// square crop, edge to edge, with no corners or frame. A tap opens it in
/// the shared image viewer; a long press offers Find in Chat.
struct LibraryPhotoTile: View {
  let item: FileRecord
  let onOpen: () -> Void
  let onFindInChat: () -> Void

  var body: some View {
    Color.clear
      .aspectRatio(1, contentMode: .fit)
      .overlay {
        AttachmentImageView(file: item.location == nil ? nil : item.file, maxPixels: 400)
      }
      .clipped()
      .contentShape(Rectangle())
      .onTapGesture(perform: onOpen)
      .contextMenu {
        if item.conversation != nil {
          Button("Find in Chat", systemImage: "bubble.left.and.text.bubble.right", action: onFindInChat)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(item.filename)
      .accessibilityAddTraits(.isButton)
  }
}
