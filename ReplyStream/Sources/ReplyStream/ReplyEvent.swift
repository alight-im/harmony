import Foundation

/// One thing that happened to a reply being written. A reply's events are
/// numbered from 0 in the order they happened, so a device that has seen the
/// first `n` asks for event `n` onwards and misses nothing.
public enum ReplyEvent: Sendable, Equatable {
  /// More of the reply's text.
  case text(String)
  /// More of the model's reasoning.
  case thinking(String)
  /// The reply's tool calls and blocks as they are now, replacing what an
  /// earlier event said. The bytes are the caller's encoding.
  case parts(Data)
  /// The reply ended and nothing follows. `failure` says why it did not
  /// finish; nil for a finished reply.
  case ended(failure: String?)
}
