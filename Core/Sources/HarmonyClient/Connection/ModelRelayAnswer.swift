import AI
import Foundation
import HarmonyCore
import Kten
import KwiftDBQUIC

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// A computer's half of a model request sent through its tunnel: takes the
/// request the server signed, makes the connection to the provider and
/// streams the raw answer back (docs/apps Data, Model requests through the
/// tunnel).
public enum ModelRelayAnswer {
  /// Why this computer did not send a request.
  public enum Failure: Error, Sendable, Equatable, LocalizedError {
    /// The request is incomplete, too large or cannot be read.
    case invalidRequest
    /// The address is not a model provider's.
    case refusedAddress(String)

    public var errorDescription: String? {
      switch self {
      case .invalidRequest: "The model request could not be read."
      case .refusedAddress(let host): "\(host) is not a model provider this computer connects to."
      }
    }
  }

  /// The hosts model logins are used and signed in with. The computer makes
  /// no other connection for the server, whatever it is asked.
  static let providerHosts: Set<String> = [
    "api.anthropic.com", "platform.claude.com", "api.openai.com", "auth.openai.com", "chatgpt.com",
    "integrate.api.nvidia.com", "openrouter.ai", "server.codeium.com",
  ]

  /// The largest request body accepted.
  public static let maximumBody = 64 * 1024 * 1024

  /// Opens a stream on `connection` for the waiting request `reservation`
  /// and answers it through `transport`.
  @available(anyAppleOS 27, *)
  public static func serve(
    _ reservation: UUID, on connection: QUICSyncTransport, through transport: any HTTPTransport
  ) async throws {
    try await connection.withTransientStream { stream in
      let hello = ModelRelayHello(reservation: reservation.uuidString)
      try await stream.write(ModelRelayFraming.encode(.metadata(KtenEncoder().encode(hello))))
      let reader = ModelRelayFrameReader(stream.incoming)
      let outcome: Result<Void, any Error>
      do {
        try await answer(
          read: { try await reader.next() }, write: { try await stream.write(ModelRelayFraming.encode($0)) },
          through: transport)
        outcome = .success(())
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        outcome = .failure(error)
      }
      stream.finishWriting()
      // Closing before the server's side has ended would break off its
      // write, and it would report that instead of the answer or the reason.
      while try await reader.next() != nil {}
      try outcome.get()
    }
  }

  /// Reads one request, sends it and writes the answer. A failure to reach
  /// the provider is told to the server as its last frame, then thrown.
  static func answer(
    read: @Sendable () async throws -> ModelRelayFrame?, write: @Sendable (ModelRelayFrame) async throws -> Void,
    through transport: any HTTPTransport
  ) async throws {
    do {
      let response = try await transport.open(try await request(read: read))
      let head = ModelRelayResponseHead(status: response.head.status, headers: response.head.headers)
      try await write(.metadata(KtenEncoder().encode(head)))
      for try await bytes in response.body { try await send(bytes, write: write) }
      try await write(.end)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      let reason = (error as? any LocalizedError)?.errorDescription ?? "\(error)"
      try await write(.failure(Data(reason.utf8.prefix(ModelRelayFraming.maximumPayload))))
      throw error
    }
  }

  /// The request the server sent, once all of it has arrived.
  private static func request(read: @Sendable () async throws -> ModelRelayFrame?) async throws -> URLRequest {
    guard case .metadata(let encoded)? = try await read() else { throw Failure.invalidRequest }
    let head = try KtenDecoder().decode(ModelRelayRequestHead.self, from: encoded)
    guard let url = URL(string: head.url), (1...3_600).contains(head.timeout) else { throw Failure.invalidRequest }
    try check(url)
    var request = URLRequest(url: url, timeoutInterval: TimeInterval(head.timeout))
    request.httpMethod = head.method
    for (name, value) in head.headers { request.setValue(value, forHTTPHeaderField: name) }
    var body = Data()
    while let frame = try await read() {
      switch frame {
      case .body(let bytes):
        guard bytes.count <= maximumBody - body.count else { throw Failure.invalidRequest }
        body.append(bytes)
      case .end:
        if !body.isEmpty { request.httpBody = body }
        return request
      case .cancel: throw CancellationError()
      case .metadata, .failure: throw Failure.invalidRequest
      }
    }
    throw ModelRelayFrameError.truncated
  }

  /// Refuses every address but a provider's own, over TLS on its usual port.
  static func check(_ url: URL) throws {
    let host = url.host()?.lowercased() ?? ""
    guard url.scheme?.lowercased() == "https", providerHosts.contains(host), url.port == nil || url.port == 443,
      url.user() == nil, url.password() == nil
    else { throw Failure.refusedAddress(host.isEmpty ? url.absoluteString : host) }
  }

  private static func send(_ bytes: Data, write: @Sendable (ModelRelayFrame) async throws -> Void) async throws {
    var rest = bytes[...]
    while !rest.isEmpty {
      try Task.checkCancellation()
      let chunk = rest.prefix(ModelRelayFraming.maximumPayload)
      try await write(.body(Data(chunk)))
      rest = rest.dropFirst(chunk.count)
    }
  }
}
