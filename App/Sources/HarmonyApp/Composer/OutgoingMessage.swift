import Foundation

/// A message the composer is sending: its text and the files waiting with it.
struct OutgoingMessage: Equatable, Sendable {
  /// Tells two sends of the same text apart.
  let id = UUID()
  let text: String
  let attachments: [PendingAttachment]
  /// Capture the quote at submission, before asynchronous uploads start.
  var replyingTo: String? = nil
  /// How it goes into a running reply; nil starts a reply (docs/DATA.md,
  /// Steering).
  var steering: Steering? = nil

  /// How a message sent while a reply runs goes into it.
  enum Steering: Equatable, Sendable {
    /// At once: the tool the reply waits on becomes a background job.
    case now
    /// At the reply's next step.
    case nextStep
  }
}
