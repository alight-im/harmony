import Foundation
import HarmonyClient
import HarmonyCore

/// A `<conv>` argument: a conversation's id, the start of one, or a fragment
/// of its title (docs/CLI.md, Commands). An ambiguous fragment fails and
/// lists the matches.
struct ConversationReference: Sendable {
  var text: String

  /// The one conversation `text` names.
  func resolve(on connection: HarmonyConnection) async throws -> ConversationRecord {
    let conversations = try await connection.conversations().synced()
    if let exact = conversations.first(where: { $0.conversation == text }) { return exact }
    let byID = conversations.filter { $0.conversation.hasPrefix(text) }
    if byID.count == 1 { return byID[0] }
    let byTitle = conversations.filter { $0.displayTitle.localizedCaseInsensitiveContains(text) }
    switch byTitle.count {
    case 0: throw AccountFailure.noConversation(text)
    case 1: return byTitle[0]
    default: throw AccountFailure.ambiguousConversation(text, byTitle.map { "\($0.conversation)  \($0.displayTitle)" })
    }
  }
}

extension ConversationRecord {
  /// The title a person sees: the given title, else the generated one.
  var displayTitle: String {
    title.isEmpty ? (generatedTitle ?? "") : title
  }
}
