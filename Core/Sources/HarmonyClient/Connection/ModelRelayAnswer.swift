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
    /// The address is not a custom endpoint of this computer's.
    case refusedEndpoint(String)
    /// Nothing answered at a custom endpoint.
    case unreachableEndpoint(String, reason: String)
    /// A custom endpoint answered with a redirect.
    case redirected(String)

    public var errorDescription: String? {
      switch self {
      case .invalidRequest: "The model request could not be read."
      case .refusedAddress(let host): "\(host) is not a model provider this computer connects to."
      case .refusedEndpoint(let origin): "\(origin) is not a custom endpoint added for this computer."
      case .unreachableEndpoint(let origin, let reason):
        "Nothing answers at \(origin) on this computer: \(reason)"
      case .redirected(let origin):
        "\(origin) answered with a redirect, which Harmony does not follow. Add the address it points to instead."
      }
    }
  }

  /// The hosts model logins are used and signed in with. The computer makes
  /// no other connection for the server, whatever it is asked.
  static let providerHosts: Set<String> = [
    "api.anthropic.com", "platform.claude.com", "api.openai.com", "auth.openai.com", "chatgpt.com",
    "integrate.api.nvidia.com", "openrouter.ai", "server.codeium.com",
  ]

  /// The custom endpoints this computer may be asked to connect to
  /// (docs/apps Data, Custom endpoints).
  public struct Endpoints: Sendable {
    /// Whether the account's synced data has an endpoint this computer holds
    /// that allows this address and method (``EndpointAddress/permits(_:method:)``).
    public var permits: @Sendable (_ url: URL, _ method: String) async throws -> Bool
    /// Connects to an endpoint: it follows no redirect and refuses a name
    /// that resolves to a link-local or metadata address.
    public var transport: any HTTPTransport

    public init(
      permits: @escaping @Sendable (URL, String) async throws -> Bool, transport: any HTTPTransport
    ) {
      self.permits = permits
      self.transport = transport
    }
  }

  /// The only request headers an endpoint is sent.
  static let endpointHeaders: Set<String> = ["authorization", "content-type", "accept"]

  /// The largest request body accepted.
  public static let maximumBody = 64 * 1024 * 1024

  /// Opens a stream on `connection` for the waiting request `reservation`
  /// and answers it through `transport`.
  @available(anyAppleOS 27, *)
  public static func serve(
    _ reservation: UUID, on connection: QUICSyncTransport, through transport: any HTTPTransport,
    endpoints: Endpoints? = nil
  ) async throws {
    try await connection.withTransientStream { stream in
      let hello = ModelRelayHello(reservation: reservation.uuidString)
      try await stream.write(ModelRelayFraming.encode(.metadata(KtenEncoder().encode(hello))))
      let reader = ModelRelayFrameReader(stream.incoming)
      let outcome: Result<Void, any Error>
      do {
        try await answer(
          read: { try await reader.next() }, write: { try await stream.write(ModelRelayFraming.encode($0)) },
          through: transport, endpoints: endpoints)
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
    through transport: any HTTPTransport, endpoints: Endpoints? = nil
  ) async throws {
    do {
      let outgoing = try await request(read: read, endpoints: endpoints)
      let response: HTTPResponse
      var acknowledged: UUID?
      if let endpoint = outgoing.endpoint, let endpoints {
        response = try await open(outgoing.request, at: endpoint, through: endpoints.transport)
      } else if let channel = outgoing.channel, let sockets = transport as? any ModelResponseTransport {
        let opened = try await sockets.openResponses(outgoing.request, channel: channel)
        if opened.connected { acknowledged = channel }
        response = opened.response
      } else {
        response = try await transport.open(outgoing.request)
      }
      let head = ModelRelayResponseHead(
        status: response.head.status, headers: response.head.headers, responseChannel: acknowledged)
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

  /// Sends a request to a custom endpoint, naming it when nothing answers
  /// there and refusing a redirect.
  private static func open(
    _ request: URLRequest, at origin: String, through transport: any HTTPTransport
  ) async throws -> HTTPResponse {
    let response: HTTPResponse
    do {
      response = try await transport.open(request)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw Failure.unreachableEndpoint(origin, reason: (error as? any LocalizedError)?.errorDescription ?? "\(error)")
    }
    guard !(300..<400).contains(response.head.status) else { throw Failure.redirected(origin) }
    return response
  }

  /// The request the server sent, once all of it has arrived, and the origin
  /// of the custom endpoint it is for, nil for a model provider's.
  private static func request(
    read: @Sendable () async throws -> ModelRelayFrame?, endpoints: Endpoints?
  ) async throws -> (request: URLRequest, endpoint: String?, channel: UUID?) {
    guard case .metadata(let encoded)? = try await read() else { throw Failure.invalidRequest }
    let head = try KtenDecoder().decode(ModelRelayRequestHead.self, from: encoded)
    if head.responseChannel != nil {
      guard head.url == "https://api.openai.com/v1/responses", head.method == "POST" else {
        throw Failure.invalidRequest
      }
    }
    guard let url = URL(string: head.url), (1...3_600).contains(head.timeout) else { throw Failure.invalidRequest }
    // A provider's own address, else exactly one of the endpoints this
    // computer holds; nothing in the request says which it is.
    var endpoint: String?
    do {
      try check(url)
    } catch let refusal as Failure {
      guard let endpoints, !providerHosts.contains(url.host()?.lowercased() ?? "") else { throw refusal }
      let origin = "\(url.scheme ?? "")://\(url.host() ?? "")" + (url.port.map { ":\($0)" } ?? "")
      guard try await endpoints.permits(url, head.method) else { throw Failure.refusedEndpoint(origin) }
      endpoint = origin
    }
    var request = URLRequest(url: url, timeoutInterval: TimeInterval(head.timeout))
    request.httpMethod = head.method
    for (name, value) in head.headers where endpoint == nil || endpointHeaders.contains(name.lowercased()) {
      request.setValue(value, forHTTPHeaderField: name)
    }
    var body = Data()
    while let frame = try await read() {
      switch frame {
      case .body(let bytes):
        guard bytes.count <= maximumBody - body.count else { throw Failure.invalidRequest }
        body.append(bytes)
      case .end:
        if !body.isEmpty { request.httpBody = body }
        return (request, endpoint, head.responseChannel)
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
