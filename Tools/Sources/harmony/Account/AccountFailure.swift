import Foundation

/// A failure of a command that acts on the account over sync.
enum AccountFailure: Error, LocalizedError {
  /// Neither flags, the environment nor a tunnel sign-in say how to sign in.
  case noSignIn
  /// The tunnel agent's credentials file exists but does not read.
  case unreadableTunnelSignIn(String, String)
  /// The server did not confirm the query or mutation in time; the second
  /// value is why the last session ended, when one did.
  case unreachable(String, String?)
  /// No conversation has this id or a title holding this text.
  case noConversation(String)
  /// Several conversations' titles hold this text.
  case ambiguousConversation(String, [String])
  /// A message id that is not in the conversation.
  case noMessage(String, conversation: String)
  /// A computer name or id that matches no tunnel device.
  case noDevice(String)
  /// A reply ended in failure; the text is the reply's failure.
  case replyFailed(String)

  var errorDescription: String? {
    switch self {
    case .noSignIn:
      "not signed in: pass --host and --token, set HARMONY_HOST and HARMONY_ACCOUNT_TOKEN, or turn on this computer's tunnel in Harmony's Settings > Tunnel"
    case .unreadableTunnelSignIn(let path, let error):
      "could not read the tunnel sign-in in \(path): \(error)"
    case .unreachable(let host, let reason):
      "the server at \(host) did not answer in time" + (reason.map { " (last session ended: \($0))" } ?? "")
    case .noConversation(let text):
      "no conversation has the id or a title holding \"\(text)\""
    case .ambiguousConversation(let text, let matches):
      "\"\(text)\" matches several conversations; pass one id:\n" + matches.joined(separator: "\n")
    case .noMessage(let message, let conversation):
      "conversation \(conversation) has no message \(message)"
    case .noDevice(let device):
      "no tunnel computer is named or has the id \"\(device)\""
    case .replyFailed(let failure):
      "the reply failed: \(failure)"
    }
  }
}
