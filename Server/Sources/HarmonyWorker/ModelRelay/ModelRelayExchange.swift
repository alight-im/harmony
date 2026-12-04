import Foundation
import HarmonyCore
import Kten

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// One model request on its stream: writes the request, then hands out the
/// provider's answer as it is read, so a slow reader slows the provider
/// rather than filling memory. The stream stays open until the answer ended
/// or its reader stopped.
actor ModelRelayExchange {
  enum Failure: Error, Sendable, Equatable {
    /// The computer's connection ended before the answer did.
    case disconnected
    /// The computer sent something that is not an answer.
    case invalidAnswer
    /// The computer could not reach the provider, and why.
    case computer(String)
  }

  /// The largest request body sent, the most a computer accepts.
  static let maximumBody = 64 * 1024 * 1024

  private var head: Result<ModelRelayResponseHead, any Error>?
  private var headWaiter: CheckedContinuation<ModelRelayResponseHead, any Error>?
  private var completion: CheckedContinuation<Void, Never>?
  private var connection: ModelRelayReservations.Connection?
  private var finished = false

  /// Whether a computer took the request.
  private(set) var isClaimed = false
  /// Whether the whole answer was read.
  private(set) var isAnswered = false

  /// Sends `request` on a claimed stream and keeps the stream open until the
  /// answer has been read.
  func serve(_ connection: ModelRelayReservations.Connection, request: URLRequest) async throws {
    guard !finished else { return }
    isClaimed = true
    self.connection = connection
    do {
      try await Self.send(request, on: connection)
      settleHead(.success(try await Self.head(from: connection)))
    } catch {
      settleHead(.failure(error))
      finish()
      throw error
    }
    guard !finished else { return }
    await withCheckedContinuation { completion = $0 }
  }

  /// The answer's status and headers, once they arrived.
  func waitForHead() async throws -> ModelRelayResponseHead {
    if let head { return try head.get() }
    return try await withCheckedThrowingContinuation { headWaiter = $0 }
  }

  /// The next bytes of the answer, or nil at its end.
  func nextBody() async throws -> Data? {
    guard !finished, let connection else { throw Failure.disconnected }
    do {
      switch try await connection.read() {
      case .body(let data): return data
      case .end:
        isAnswered = true
        finish()
        return nil
      case .failure(let reason): throw Failure.computer(String(decoding: reason, as: UTF8.self))
      case .cancel, nil: throw Failure.disconnected
      case .metadata: throw Failure.invalidAnswer
      }
    } catch {
      finish()
      throw error
    }
  }

  /// Gives the request up: whoever waits for the head gets `error`, and the
  /// stream closes.
  func cancel(_ error: any Error = CancellationError()) {
    settleHead(.failure(error))
    finish()
  }

  private func settleHead(_ result: Result<ModelRelayResponseHead, any Error>) {
    guard head == nil else { return }
    head = result
    headWaiter?.resume(with: result)
    headWaiter = nil
  }

  private func finish() {
    finished = true
    completion?.resume()
    completion = nil
    connection = nil
  }

  private static func head(from connection: ModelRelayReservations.Connection) async throws -> ModelRelayResponseHead {
    switch try await connection.read() {
    case .metadata(let encoded):
      let head = try KtenDecoder().decode(ModelRelayResponseHead.self, from: encoded)
      guard (100...599).contains(head.status) else { throw Failure.invalidAnswer }
      return head
    case .failure(let reason): throw Failure.computer(String(decoding: reason, as: UTF8.self))
    case .cancel, nil: throw Failure.disconnected
    case .body, .end: throw Failure.invalidAnswer
    }
  }

  private static func send(_ request: URLRequest, on connection: ModelRelayReservations.Connection) async throws {
    guard let url = request.url, request.httpBodyStream == nil, (request.httpBody?.count ?? 0) <= maximumBody else {
      throw Failure.invalidAnswer
    }
    let head = ModelRelayRequestHead(
      url: url.absoluteString, method: request.httpMethod ?? "GET", headers: request.allHTTPHeaderFields ?? [:],
      timeout: ModelRelay.seconds(request))
    try await connection.write(.metadata(KtenEncoder().encode(head)))
    var rest = (request.httpBody ?? Data())[...]
    while !rest.isEmpty {
      let chunk = rest.prefix(ModelRelayFraming.maximumPayload)
      try await connection.write(.body(Data(chunk)))
      rest = rest.dropFirst(chunk.count)
    }
    try await connection.write(.end)
    await connection.finish()
  }
}
