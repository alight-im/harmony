import AI
import Foundation
import HarmonyCore
import KwiftDB
import KwiftDBQUIC
import Kten
import Logging

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Sends model requests through the tunnel of one of the account's own
/// computers, so no request made with a person's login leaves from the
/// server's address (docs/apps Data, Model requests through the tunnel).
///
/// The server signs each request. It queues a tunnel call that names only a
/// waiting request; the computer answers it by opening a stream beside its
/// sync session, receives the request there, connects to the provider and
/// streams the raw answer back. Nothing of the request is written to a row.
public struct ModelRelay: Sendable {
  /// The error kind of a request whose computer is offline or gone.
  public static let unreachable = "model_tunnel"

  /// How long an online computer has to take a request.
  static let claimTimeout = Duration.seconds(20)

  /// How many requests may wait for their computer at once.
  static let capacity = 512

  /// How many requests one computer may carry at once.
  public static let streamsPerComputer = 100

  static let logger = Logger(label: "harmony.model-relay")

  let reservations = ModelRelayReservations(capacity: Self.capacity)
  let claimTimeout: Duration
  let devices: @Sendable (_ owner: String) async throws -> [TunnelDeviceRecord]
  let enqueue: @Sendable (TunnelCallRecord) async throws -> Void
  let cancelCall: @Sendable (_ owner: String, _ call: String) async throws -> Void

  /// Reaches computers with the worker's tunnel calls.
  public init(server: SyncServer, database: Database) {
    self.init(
      devices: { owner in
        try await WorkerReads.read(database) { rows in
          try await rows.all(TunnelDeviceRecord.self, where: [.equals("owner", owner)])
        }
      },
      enqueue: { try await server.call(.tunnelCallStart, TunnelCallStart(record: $0)) },
      cancelCall: {
        try await server.call(.tunnelCallCancel, TunnelCallCancel(owner: $0, call: $1, at: Self.milliseconds()))
      })
  }

  init(
    claimTimeout: Duration = Self.claimTimeout,
    devices: @escaping @Sendable (String) async throws -> [TunnelDeviceRecord],
    enqueue: @escaping @Sendable (TunnelCallRecord) async throws -> Void,
    cancelCall: @escaping @Sendable (String, String) async throws -> Void
  ) {
    self.claimTimeout = claimTimeout
    self.devices = devices
    self.enqueue = enqueue
    self.cancelCall = cancelCall
  }

  /// A transport whose requests leave from `device`; with no device, from
  /// the account's machine seen most recently.
  public func transport(owner: String, device: String?) -> any HTTPTransport {
    ModelRelayTransport(relay: self, owner: owner, device: device)
  }

  /// Serves a stream a signed-in computer opened: what `SyncHost` is given.
  public func accept(caller: Caller, stream: TransientStream) async throws {
    let reader = ModelRelayFrameReader(stream.incoming)
    guard case .metadata(let encoded)? = try await reader.next(),
      let id = UUID(uuidString: try KtenDecoder().decode(ModelRelayHello.self, from: encoded).reservation)
    else { throw ModelRelayExchange.Failure.invalidAnswer }
    let handler = try await reservations.claim(id, caller: caller)
    try await handler(
      ModelRelayReservations.Connection(
        read: { try await reader.next() },
        write: { try await stream.write(ModelRelayFraming.encode($0)) },
        finish: { stream.finishWriting() }))
  }

  // MARK: One request

  /// The computer that sends for `owner`, checked to be online.
  func computer(_ device: String?, of owner: String) async throws -> TunnelDeviceRecord {
    let all = try await devices(owner)
    let now = Self.milliseconds()
    guard let device else {
      let machines = all.filter { !$0.isCloud && $0.isOnline(at: now) }
      guard let newest = machines.max(by: { ($0.seen ?? .min, $0.device) < ($1.seen ?? .min, $1.device) }) else {
        throw Self.failure(
          "None of your computers is online: model requests go through one of them. Open Harmony on a computer, or check its tunnel.")
      }
      return newest
    }
    guard let found = all.first(where: { $0.device == device }) else {
      throw Self.failure(
        "The computer this model request goes through is no longer set up. Sign in to the provider again on one of your computers.")
    }
    guard found.isOnline(at: now) else {
      throw Self.failure(
        "\(found.name) is offline: model requests go through it. Open Harmony on it, or check its tunnel.")
    }
    return found
  }

  func open(_ request: URLRequest, owner: String, device: String?) async throws -> HTTPResponse {
    let computer = try await computer(device, of: owner)
    let exchange = ModelRelayExchange()
    let reservation: UUID
    do {
      reservation = try await reservations.reserve(for: owner) { try await exchange.serve($0, request: request) }
    } catch {
      Self.logger.error("too many model requests wait for a computer", metadata: ["device": "\(computer.device)"])
      throw Self.failure("Too many model requests are waiting for your computers. Try again shortly.", status: 503)
    }
    let ticket = Ticket(relay: self, exchange: exchange, reservation: reservation, owner: owner)
    let head: ModelRelayResponseHead
    do {
      let at = Self.milliseconds()
      try await enqueue(
        TunnelCallRecord(
          owner: owner, call: ticket.call, device: computer.device, conversation: "",
          input: TunnelCallInput(
            tool: .modelRelay, request: try KtenEncoder().encode(ModelRelayHello(reservation: reservation.uuidString))),
          folder: "", created: at, updated: at))
      head = try await waitForHead(exchange, seconds: Self.seconds(request), computer: computer)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      Self.logger.error(
        "model request not sent", metadata: ["device": "\(computer.device)", "error": "\(error)"])
      throw Self.described(error, computer: computer)
    }
    let body = AsyncThrowingStream<Data, any Error>(unfolding: {
      do {
        // Held until the body is read or dropped: then the stream closes.
        return try await ticket.exchange.nextBody()
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        Self.logger.error("model answer broke off", metadata: ["device": "\(computer.device)", "error": "\(error)"])
        throw Self.described(error, computer: computer)
      }
    })
    return HTTPResponse(head: HTTPResponseHead(status: head.status, headers: head.headers), body: body)
  }

  /// The answer's head, or why none came: nobody took the request within
  /// ``claimTimeout``, or the provider did not answer in the request's time.
  private func waitForHead(
    _ exchange: ModelRelayExchange, seconds: Int, computer: TunnelDeviceRecord
  ) async throws -> ModelRelayResponseHead {
    let claimTimeout = claimTimeout
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: ModelRelayResponseHead?.self) { group in
        group.addTask { try await exchange.waitForHead() }
        group.addTask {
          try await Task.sleep(for: claimTimeout)
          guard await exchange.isClaimed else {
            await exchange.cancel(
              Self.failure(
                "\(computer.name) did not take the model request. Update Harmony on it, or restart its tunnel."))
            return nil
          }
          try await Task.sleep(for: .seconds(seconds))
          await exchange.cancel(AIError.transport("The provider did not answer in time."))
          return nil
        }
        defer { group.cancelAll() }
        // The timer answers nil after failing the exchange, whose error is
        // then the other task's.
        while let first = try await group.next() { if let first { return first } }
        throw ModelRelayExchange.Failure.disconnected
      }
    } onCancel: {
      Task { await exchange.cancel() }
    }
  }

  /// How long `request` may wait for the provider, in whole seconds.
  static func seconds(_ request: URLRequest) -> Int {
    let interval = request.timeoutInterval
    return interval.isFinite ? Int(min(max(interval.rounded(.up), 1), 3_600)) : 3_600
  }

  private static func described(_ error: any Error, computer: TunnelDeviceRecord) -> any Error {
    switch error {
    case is AIError: error
    case ModelRelayExchange.Failure.computer(let reason):
      AIError.transport("\(computer.name) could not reach the provider: \(reason)")
    case ModelRelayExchange.Failure.disconnected, is ModelRelayFrameError:
      AIError.transport("\(computer.name) disconnected during the model request.")
    default: AIError.transport("The model request through \(computer.name) failed: \(error)")
    }
  }

  static func failure(_ message: String, status: Int = 424) -> AIError {
    .service(ServiceFailure(status: status, kind: unreachable, message: message))
  }

  static func milliseconds() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

  /// Ends a request everywhere once nobody reads its answer any more: its
  /// reservation, its stream and the computer's call.
  private final class Ticket: Sendable {
    let relay: ModelRelay
    let exchange: ModelRelayExchange
    let reservation: UUID
    let owner: String
    let call = UUID().uuidString.lowercased()

    init(relay: ModelRelay, exchange: ModelRelayExchange, reservation: UUID, owner: String) {
      self.relay = relay
      self.exchange = exchange
      self.reservation = reservation
      self.owner = owner
    }

    deinit {
      let (relay, exchange, reservation, owner, call) = (relay, exchange, reservation, owner, call)
      Task {
        await relay.reservations.cancel(reservation)
        let ended = await exchange.isAnswered
        await exchange.cancel()
        // A read answer ends the computer's call by itself.
        guard !ended else { return }
        do { try await relay.cancelCall(owner, call) } catch {
          ModelRelay.logger.error("relay call not cancelled", metadata: ["call": "\(call)", "error": "\(error)"])
        }
      }
    }
  }
}

/// The HTTP transport of one computer's tunnel.
private struct ModelRelayTransport: HTTPTransport {
  let relay: ModelRelay
  let owner: String
  let device: String?

  func open(_ request: URLRequest) async throws -> HTTPResponse {
    try await relay.open(request, owner: owner, device: device)
  }
}
