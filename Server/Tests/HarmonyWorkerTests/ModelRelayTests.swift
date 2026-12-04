import AI
import Foundation
import HarmonyClient
import HarmonyCore
import KwiftDB
import KwiftDBQUIC
import Kten
import Testing

@testable import HarmonyWorker

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A model request made with a login leaves from the person's own computer:
/// the server's half and the computer's half over real QUIC on loopback
/// (docs/apps Data, Model requests through the tunnel).
@Suite("Model relay", .timeLimit(.minutes(1)))
struct ModelRelayTests {
  static func request(body: Data? = Data("question".utf8)) throws -> URLRequest {
    var request = URLRequest(url: try #require(URL(string: "https://api.anthropic.com/v1/messages")))
    request.httpMethod = "POST"
    request.setValue("Bearer login-token", forHTTPHeaderField: "Authorization")
    request.httpBody = body
    request.timeoutInterval = 20
    return request
  }

  static func read(_ response: HTTPResponse) async throws -> Data {
    var all = Data()
    for try await bytes in response.body { all.append(bytes) }
    return all
  }

  @Test("the computer sends the signed request and its answer comes back whole")
  func roundTrip() async throws {
    let question = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0) })
    let answer = Data((0..<500_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
    try await Loopback.run(provider: Provider(status: 429, headers: ["retry-after": "7"], chunks: [answer, answer])) {
      loopback in
      let tunnel = loopback.relay.transport(owner: "ada", device: "studio")
      let response = try await tunnel.open(try Self.request(body: question))
      #expect(response.head.status == 429)
      #expect(response.head.headers["retry-after"] == "7")
      #expect(try await Self.read(response) == answer + answer)
      let sent = try #require(await loopback.provider.requests.first)
      #expect(sent.httpBody == question)
      #expect(sent.httpMethod == "POST")
      #expect(sent.value(forHTTPHeaderField: "Authorization") == "Bearer login-token")
      // What is stored names a waiting request and nothing of it.
      let call = try #require(await loopback.calls.first)
      #expect(call.device == "studio")
      #expect(!String(decoding: call.input.request ?? Data(), as: UTF8.self).contains("login-token"))
    }
  }

  @Test("an answer arrives as the provider sends it, not once it is complete")
  func streams() async throws {
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let provider = Provider(status: 200, chunks: [Data("first".utf8), Data("second".utf8)], gate: gate)
    try await Loopback.run(provider: provider) { loopback in
      let response = try await loopback.relay.transport(owner: "ada", device: "studio").open(try Self.request())
      var body = response.body.makeAsyncIterator()
      #expect(try await body.next() == Data("first".utf8))
      open.yield()
      open.finish()
      #expect(try await body.next() == Data("second".utf8))
      #expect(try await body.next() == nil)
    }
  }

  @Test("many requests share one computer's connection")
  func concurrent() async throws {
    try await Loopback.run(provider: Provider(status: 200, chunks: [Data("ok".utf8)])) { loopback in
      try await withThrowingTaskGroup(of: Data.self) { group in
        for _ in 0..<40 {
          group.addTask {
            try await Self.read(
              try await loopback.relay.transport(owner: "ada", device: "studio").open(try Self.request()))
          }
        }
        for try await body in group { #expect(body == Data("ok".utf8)) }
      }
    }
  }

  @Test("a provider the computer cannot reach fails with the computer's reason")
  func providerUnreachable() async throws {
    try await Loopback.run(provider: Provider(failure: "no route to host")) { loopback in
      let tunnel = loopback.relay.transport(owner: "ada", device: "studio")
      let error = await #expect(throws: AIError.self) { try await tunnel.open(try Self.request()) }
      guard case .transport(let message)? = error else {
        Issue.record("not a transport error: \(String(describing: error))")
        return
      }
      #expect(message.contains("Studio"))
      #expect(message.contains("no route to host"))
    }
  }

  // MARK: Without a connection

  static func relay(
    seen: Int64?, claimTimeout: Duration = .milliseconds(50), calls: Calls = Calls()
  ) -> ModelRelay {
    ModelRelay(
      claimTimeout: claimTimeout,
      devices: { _ in [Loopback.device("studio", name: "Studio", seen: seen)] },
      enqueue: { await calls.add($0) }, cancelCall: { _, call in await calls.cancel(call) })
  }

  static func message(_ error: AIError?) -> String? {
    guard case .service(let failure)? = error, failure.kind == ModelRelay.unreachable else { return nil }
    return failure.message
  }

  @Test("an offline computer fails the request at once, by name, and queues nothing")
  func offline() async throws {
    let calls = Calls()
    let relay = Self.relay(seen: nil, calls: calls)
    let named = await #expect(throws: AIError.self) {
      try await relay.transport(owner: "ada", device: "studio").open(try Self.request())
    }
    #expect(Self.message(named)?.contains("Studio is offline") == true)
    let any = await #expect(throws: AIError.self) {
      try await relay.transport(owner: "ada", device: nil).open(try Self.request())
    }
    #expect(Self.message(any)?.contains("None of your computers is online") == true)
    #expect(await calls.added.isEmpty)
  }

  @Test("a computer that never takes the request fails it and its call is cancelled")
  func unclaimed() async throws {
    let calls = Calls()
    let relay = Self.relay(seen: ModelRelay.milliseconds(), calls: calls)
    let error = await #expect(throws: AIError.self) {
      try await relay.transport(owner: "ada", device: "studio").open(try Self.request())
    }
    #expect(Self.message(error)?.contains("Update Harmony") == true)
    let call = try #require(await calls.added.first).call
    #expect(await calls.firstCancelled() == call)
  }

  @Test("a waiting request is only for its own account's computers, once")
  func claims() async throws {
    let reservations = ModelRelayReservations(capacity: 1)
    let id = try await reservations.reserve(for: "ada") { _ in }
    await #expect(throws: ModelRelayReservations.Failure.full) { try await reservations.reserve(for: "ada") { _ in } }
    let other = Caller(client: .zero, identity: .text("bob"))
    await #expect(throws: ModelRelayReservations.Failure.notWaiting) { _ = try await reservations.claim(id, caller: other) }
    let mine = Caller(client: .zero, identity: .text("ada"))
    _ = try await reservations.claim(id, caller: mine)
    await #expect(throws: ModelRelayReservations.Failure.notWaiting) { _ = try await reservations.claim(id, caller: mine) }
  }
}

/// The calls a relay queued and cancelled.
actor Calls {
  private(set) var added: [TunnelCallRecord] = []
  private let (cancellations, cancelled) = AsyncStream.makeStream(of: String.self)

  func add(_ call: TunnelCallRecord) { added.append(call) }
  func cancel(_ call: String) { cancelled.yield(call) }

  /// The first cancelled call, once there is one.
  func firstCancelled() async -> String? {
    for await call in cancellations { return call }
    return nil
  }
}

/// A provider that answers every request the same way.
private actor Provider: HTTPTransport {
  private(set) var requests: [URLRequest] = []
  private let status: Int
  private let headers: [String: String]
  private let chunks: [Data]
  private let gate: AsyncStream<Void>?
  private let failure: String?

  init(
    status: Int = 200, headers: [String: String] = [:], chunks: [Data] = [], gate: AsyncStream<Void>? = nil,
    failure: String? = nil
  ) {
    self.status = status
    self.headers = headers
    self.chunks = chunks
    self.gate = gate
    self.failure = failure
  }

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    requests.append(request)
    if let failure { throw AIError.transport(failure) }
    let (chunks, gate) = (chunks, gate)
    // With a gate, every chunk after the first waits for it.
    let body = AsyncThrowingStream<Data, any Error> { stream in
      let task = Task {
        for (index, chunk) in chunks.enumerated() {
          if index > 0, let gate { for await _ in gate { break } }
          stream.yield(chunk)
        }
        stream.finish()
      }
      stream.onTermination = { _ in task.cancel() }
    }
    return HTTPResponse(head: HTTPResponseHead(status: status, headers: headers), body: body)
  }
}

/// A sync host and one signed-in computer on loopback, wired as harmonyd and
/// the tunnel agent wire them; the queued calls reach the computer directly.
private struct Loopback: Sendable {
  let relay: ModelRelay
  let provider: Provider
  let queue: Calls

  var calls: [TunnelCallRecord] { get async { await queue.added } }

  static func device(_ id: String, name: String, seen: Int64?) -> TunnelDeviceRecord {
    TunnelDeviceRecord(
      owner: "ada", device: id, name: name, platform: .macOS, keyHash: "hash", seen: seen, created: 1)
  }

  static func run(provider: Provider, _ body: @Sendable (Loopback) async throws -> Void) async throws {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmony-relay-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let tls = try LoopbackTLSFixture.credentials(in: root.appending(path: "tls"))
    let functions = try Functions(queries: [], mutations: [])
    let database = try Database(directory: root.appending(path: "server"))
    let server = SyncServer(database: database, functions: functions) { $0 }
    let queue = Calls()
    let (queued, sink) = AsyncStream.makeStream(of: TunnelCallRecord.self)
    let relay = ModelRelay(
      devices: { _ in [device("studio", name: "Studio", seen: ModelRelay.milliseconds())] },
      enqueue: {
        await queue.add($0)
        sink.yield($0)
      }, cancelCall: { _, call in await queue.cancel(call) })
    let host = try await SyncHost.bind(
      server: server, port: 0, certificate: tls.certificate,
      transientStreams: { caller, stream in try await relay.accept(caller: caller, stream: stream) },
      transientStreamLimit: ModelRelay.streamsPerComputer)
    let replica = try Replica(directory: root.appending(path: "replica"), functions: functions)
    let transport = QUICSyncTransport(replica: replica, host: "localhost", port: host.port, trust: tls.trust)
    let (events, eventSink) = AsyncStream.makeStream(of: SessionEvent.self)

    try await withThrowingTaskGroup(of: Void.self) { group in
      defer { group.cancelAll() }
      group.addTask { await host.run() }
      group.addTask { await transport.run(credentials: .text("ada")) { eventSink.yield($0) } }
      for await event in events {
        if case .replica(.welcomed) = event { break }
        if case .closed(let reason) = event {
          Issue.record("the computer did not connect: \(reason ?? "")")
          return
        }
      }
      group.addTask {
        await withDiscardingTaskGroup { calls in
          for await call in queued {
            calls.addTask {
              do {
                let hello = try KtenDecoder().decode(ModelRelayHello.self, from: call.input.request ?? Data())
                let id = try #require(UUID(uuidString: hello.reservation))
                try await ModelRelayAnswer.serve(id, on: transport, through: provider)
              } catch {
                // The server's half says what the failure means to a person.
                print("computer's half ended: \(error)")
              }
            }
          }
        }
      }
      try await body(Loopback(relay: relay, provider: provider, queue: queue))
    }
    try await database.close()
    try FileManager.default.removeItem(at: root)
  }
}
