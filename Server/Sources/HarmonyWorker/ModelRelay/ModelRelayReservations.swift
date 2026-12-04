import Foundation
import HarmonyCore
import KwiftDB

/// The model requests waiting for a computer to open their stream. They live
/// in this server's memory only.
actor ModelRelayReservations {
  /// The two directions of a claimed stream, one frame at a time.
  struct Connection: Sendable {
    /// The next incoming frame, or nil at a clean end.
    let read: @Sendable () async throws -> ModelRelayFrame?
    /// Writes a frame, waiting while the connection is full.
    let write: @Sendable (ModelRelayFrame) async throws -> Void
    /// Ends the outgoing direction after its last frame.
    let finish: @Sendable () async -> Void
  }

  /// Serves a claimed stream until its request is done with it.
  typealias Handler = @Sendable (Connection) async throws -> Void

  enum Failure: Error, Equatable {
    /// Too many requests are waiting.
    case full
    /// No request with this id waits for the caller's account: it was already
    /// claimed, it stopped waiting, or it is another account's.
    case notWaiting
  }

  private let capacity: Int
  private var pending: [UUID: (owner: String, handler: Handler)] = [:]

  init(capacity: Int) {
    precondition(capacity > 0)
    self.capacity = capacity
  }

  /// Adds a request only `owner`'s computers may claim, once.
  func reserve(for owner: String, handler: @escaping Handler) throws -> UUID {
    guard pending.count < capacity else { throw Failure.full }
    let id = UUID()
    pending[id] = (owner, handler)
    return id
  }

  /// Takes the request `id` for a signed-in caller. Another account's caller
  /// is refused and the request goes on waiting for its own computer.
  func claim(_ id: UUID, caller: Caller) throws -> Handler {
    let owner = try caller.owner
    guard let waiting = pending[id], waiting.owner == owner else { throw Failure.notWaiting }
    pending[id] = nil
    return waiting.handler
  }

  /// Stops waiting; does nothing once claimed.
  func cancel(_ id: UUID) { pending[id] = nil }
}
