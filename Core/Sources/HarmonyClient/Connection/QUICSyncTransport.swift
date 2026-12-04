import KwiftDB
import KwiftDBQUIC

/// A ``SyncTransport`` over QUIC: a `SyncLink` dialing one Harmony server.
///
/// Each session gets a fresh link, so a cancelled session never leaves a
/// finished event stream behind for the next one.
@available(anyAppleOS 27, *)
public actor QUICSyncTransport: SyncTransport {
  /// The server's host name; also the TLS server name.
  public nonisolated let host: String
  /// The server's UDP port.
  public nonisolated let port: Int
  /// Which certificates the server may present.
  public nonisolated let trust: SyncTrust
  private let replica: Replica
  private var link: SyncLink?

  /// Creates a transport that carries `replica` to `host`:`port`.
  ///
  /// - Parameter trust: Defaults to the platform's roots, for a server with a
  ///   publicly issued certificate.
  public init(replica: Replica, host: String, port: Int, trust: SyncTrust = .systemRoots) {
    self.replica = replica
    self.host = host
    self.port = port
    self.trust = trust
  }

  public func run(credentials: Value, events handler: @Sendable (SessionEvent) async -> Void) async {
    let link = SyncLink(replica: replica)
    self.link = link
    defer { self.link = nil }
    let (host, port, trust) = (host, port, trust)
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await link.run(host: host, port: port, credentials: credentials, trust: trust) }
      for await event in link.events {
        switch event {
        case .connected:
          await handler(.opened)
        case .replica(let event):
          await handler(.replica(event))
        case .disconnected(let reason):
          await handler(.closed(reason: reason))
          return
        }
      }
    }
  }

  public func flush() async { await link?.send() }

  /// Opens a stream beside sync on the current signed-in connection. It
  /// closes when `operation` returns; its bytes never enter the replica.
  ///
  /// - Throws: `SyncTransportError.notAuthenticated` while disconnected.
  public func withTransientStream<Result: Sendable>(
    _ operation: @escaping @Sendable (TransientStream) async throws -> Result
  ) async throws -> Result {
    guard let link else { throw SyncTransportError.notAuthenticated }
    return try await link.withTransientStream(operation)
  }
}
