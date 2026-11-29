import HarmonyClient
import Foundation
import HarmonyCore

/// One search hit: a conversation by its title, a message by its text, or a
/// stored file by its name, with what its row shows and where opening it goes.
struct SearchResult: Identifiable {
  enum Kind {
    case chat
    case image
    case document
  }

  let id: String
  let kind: Kind
  let title: String
  let detail: String
  let systemImage: String
  /// Where opening it goes: the conversation, or the Library for a file
  /// that belongs to none.
  let destination: PendingNavigation
  /// The conversation it opens, if any, kept warm while its row shows.
  let conversation: String?

  /// A conversation whose title matched.
  init(conversation: ConversationRecord) {
    id = "chat:\(conversation.conversation)"
    kind = .chat
    title = conversation.title
    detail = "Updated \(DateFormattingService().relative(Date(milliseconds: conversation.updated)))"
    systemImage = conversation.kind == .work ? "hammer" : "bubble.left"
    destination = .conversation(id: conversation.conversation, project: conversation.project, kind: conversation.kind)
    self.conversation = conversation.conversation
  }

  /// A message whose text matched, shown with its conversation's title.
  init(hit: MessageSearchHit) {
    id = "message:\(hit.message)"
    kind = .chat
    title = hit.title
    detail = hit.snippet
    systemImage = hit.kind == .work ? "hammer" : "bubble.left"
    destination = .conversation(id: hit.conversation, project: hit.project)
    conversation = hit.conversation
  }

  /// A file whose name matched.
  init(file: FileRecord) {
    id = "file:\(file.file)"
    kind = file.isImage ? .image : .document
    title = file.filename
    detail = file.typeLabel
    systemImage = file.libraryIcon
    destination = file.conversation.map { .conversation(id: $0, project: nil) } ?? .page(.library)
    conversation = file.conversation
  }
}
