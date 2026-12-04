import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB

/// A ``SyncTransport`` that carries a replica to a `SyncServer` in the same
/// process: no network, but the same session shape as the QUIC one.
///
/// Transitions the server queues for a session it did not just answer reach
/// it through ``pull(_:)``; the harness feeds that from `outboxSignals`.
actor InProcessTransport: SyncTransport {
  private let server: SyncServer
  private let replica: Replica
  private var connection: UUID?
  private var sink: AsyncStream<SessionEvent>.Continuation?
  private var dropSink: AsyncStream<Void>.Continuation?
  /// The sync messages this transport sent to the server, for tests to inspect.
  private var sent: [SyncMessage] = []

  init(server: SyncServer, replica: Replica) {
    self.server = server
    self.replica = replica
  }

  /// Ends the open session as a lost network would.
  func drop() { dropSink?.yield() }

  /// How many `unsubscribe` messages the server has received.
  var unsubscribes: Int {
    sent.filter { if case .unsubscribe = $0 { true } else { false } }.count
  }

  func run(credentials: Value, events handler: @Sendable (SessionEvent) async -> Void) async {
    let (events, sink) = AsyncStream.makeStream(of: SessionEvent.self, bufferingPolicy: .unbounded)
    let (drops, dropSink) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    self.sink = sink
    self.dropSink = dropSink
    defer {
      self.sink = nil
      self.dropSink = nil
    }
    await withTaskGroup(of: Void.self) { group in
      group.addTask {
        await self.session(credentials: credentials, drops: drops)
        await self.close(sink)
      }
      for await event in events {
        await handler(event)
        if case .closed = event { return }
      }
    }
  }

  /// Whether messages to the server wait in the replica, as on a slow
  /// network: the server has not seen them, so it has not answered.
  private var holding = false

  /// Keeps the replica's messages from the server until ``release()``.
  func hold() { holding = true }

  /// Sends what ``hold()`` kept back, in order.
  func release() async {
    holding = false
    await flush()
  }

  func flush() async {
    // Until the session is registered, messages stay queued in the replica.
    guard connection != nil, !holding else { return }
    for message in await replica.takeOutgoing() { await deliver(message) }
  }

  /// Hands the replica what the server queued for `id` while it was idle.
  func pull(_ id: UUID) async {
    guard connection == id else { return }
    await relay(await server.drain(id))
  }

  /// The first error the session met, which ends it with this reason.
  private var failure: String?

  private func close(_ sink: AsyncStream<SessionEvent>.Continuation) {
    sink.yield(.closed(reason: failure))
  }

  private func session(credentials: Value, drops: AsyncStream<Void>) async {
    failure = nil
    let hello: [SyncMessage]
    do {
      hello = try await replica.connect(credentials: credentials)
    } catch {
      failure = "the replica could not connect: \(error)"
      return
    }
    guard case .hello(let client, let credentials)? = hello.first else { return }
    switch await server.connect(client: client, credentials: credentials) {
    case .refused(let message):
      await relay([message])
      await disconnectReplica()
    case .accepted(let id, let welcome):
      connection = id
      sink?.yield(.opened)
      await relay([welcome])
      for message in hello.dropFirst() { await deliver(message) }
      for message in await replica.takeOutgoing() { await deliver(message) }
      for await _ in drops { break }
      connection = nil
      await server.disconnect(id)
      await disconnectReplica()
    }
  }

  private func disconnectReplica() async {
    do {
      try await replica.disconnect()
    } catch {
      failure = failure ?? "the replica could not disconnect: \(error)"
    }
  }

  private func deliver(_ message: SyncMessage) async {
    guard let connection else { return }
    sent.append(message)
    do {
      await relay(try await server.receive(message, from: connection))
    } catch {
      failure = failure ?? "the server could not receive a message: \(error)"
    }
  }

  private func relay(_ messages: [SyncMessage]) async {
    for message in messages {
      do {
        for event in try await replica.receive(message) { sink?.yield(.replica(event)) }
      } catch {
        failure = failure ?? "the replica could not receive a message: \(error)"
      }
    }
  }
}
