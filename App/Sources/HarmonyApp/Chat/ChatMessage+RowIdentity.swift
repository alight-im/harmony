import HarmonyClient
import HarmonyCore

extension ChatMessage {
  /// The identity of the message's row in the list.
  ///
  /// A reply is known by the message it answers: the branch shows one reply
  /// per message, and while a sent message waits, the list shows a stand-in
  /// reply (`<message>:reply`, see ``ConversationModel/shownMessages``) that
  /// the worker's reply replaces when it starts. Sharing the row keeps that
  /// swap from tearing the reply's bubble down and building it again, which
  /// read as the reply vanishing and coming back.
  var rowIdentity: String {
    guard role == .assistant, let parent = record.parent else { return id }
    return "\(parent):reply"
  }
}
