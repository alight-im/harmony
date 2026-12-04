import HarmonyCore
import KwiftDB

/// The results of a query, as an `AsyncSequence` of ``Snapshot``s that yields
/// whenever the replica's view of the query changes.
///
/// The first snapshot is the replica's local value, available at once and
/// while offline, with `isSynced` false. Local mutations change it at once. When
/// the server has sent the query's complete result, and again after every
/// reconnect, a snapshot arrives with `isSynced` true. Use ``values`` when
/// only the value matters.
///
/// Iterating subscribes; ending the loop, breaking out of it or cancelling its
/// task unsubscribes. Values arrive newest-wins: a slow reader skips
/// intermediate results, never sees them out of order. A result that cannot be
/// decoded as `Result` throws.
///
/// ```swift
/// for try await messages in connection.messages(in: id) { ... }
/// ```
public struct LiveQuery<Result: Decodable & Sendable>: AsyncSequence, Sendable {
  public typealias Element = Snapshot

  /// A query's result and whether the server has confirmed it.
  public struct Snapshot: Sendable {
    /// The result over the replica's local view, pending mutations included.
    public var value: Result
    /// Whether the server has sent the query's complete result in the current
    /// session. False means "not synced yet" (or offline), not "empty".
    public var isSynced: Bool
  }

  /// Just the values, for readers that do not care about readiness.
  public var values: AsyncMapSequence<LiveQuery, Result> { map(\.value) }

  let connection: HarmonyConnection
  let name: HarmonyQueryName
  let arguments: any Encodable & Sendable

  init(connection: HarmonyConnection, name: HarmonyQueryName, arguments: any Encodable & Sendable) {
    self.connection = connection
    self.name = name
    self.arguments = arguments
  }

  /// Reads the local result before starting the transport. A replica that
  /// hasn't received this query's tables yet has no result. It must not
  /// wait for a server event just to let the window open.
  func localValue() async throws -> Result? {
    let replica = connection.replica
    let encoded = try ValueEncoder().encode(arguments)
    let id = try await replica.subscribe(name: name.rawValue, arguments: encoded)
    let value = await replica.value(of: id)
    try await replica.unsubscribe(id)
    guard let value else { return nil }
    return try ValueDecoder().decode(Result.self, from: value)
  }

  public func makeAsyncIterator() -> Iterator {
    Iterator(query: self)
  }

  public struct Iterator: AsyncIteratorProtocol {
    private let query: LiveQuery
    private var values: AsyncStream<HarmonyConnection.QueryUpdate>.Iterator?

    fileprivate init(query: LiveQuery) { self.query = query }

    public mutating func next(isolation actor: isolated (any Actor)? = #isolation) async throws -> Snapshot? {
      if values == nil {
        values = try await query.connection.watch(query.name, arguments: query.arguments).makeAsyncIterator()
      }
      guard var iterator = values else { return nil }
      let update = await iterator.next(isolation: actor)
      values = iterator
      guard let update else { return nil }
      return try await Self.decode(update)
    }

    /// Decodes a result away from the caller's actor: a long conversation's
    /// rows take long enough to decode that doing it on the main actor would
    /// freeze the interface.
    @concurrent private static func decode(_ update: HarmonyConnection.QueryUpdate) async throws -> Snapshot {
      Snapshot(value: try ValueDecoder().decode(Result.self, from: update.value), isSynced: update.isSynced)
    }
  }
}
