import Foundation

/// A message the composer is sending: its text and the files waiting with it.
struct OutgoingMessage: Equatable, Sendable {
  /// Tells two sends of the same text apart.
  let id = UUID()
  let text: String
  let attachments: [PendingAttachment]
}
