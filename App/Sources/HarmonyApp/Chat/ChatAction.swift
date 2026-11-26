import Foundation
import HarmonyClient
import HarmonyCore

/// A request from the message menus, run by the screen's `.task(id:)` so no
/// unstructured task is kept.
struct ChatAction: Equatable {
  /// What to do.
  enum Kind: Equatable {
    /// Answer again the message, or the user message the reply answers.
    case retry(ChatMessage)
    /// Send the text as a new version of the message.
    case edit(ChatMessage, text: String)
    /// Show another version of a message: the branch through the sibling with this id.
    case show(version: String)
  }

  /// Distinguishes two identical requests in a row.
  let id = UUID()
  let kind: Kind

  /// Runs the action on `model`.
  @MainActor
  func perform(on model: ConversationModel) async {
    switch kind {
    case .retry(let message): await model.retry(message)
    case .edit(let message, let text): await model.edit(message, to: text)
    case .show(let version): await model.show(version: version)
    }
  }
}
