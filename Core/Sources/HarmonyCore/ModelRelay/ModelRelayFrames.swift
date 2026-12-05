import AI
import Foundation
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Carries Responses turns on one provider socket. The random channel is
/// private to this relay and never becomes an HTTP header or a model input.
public protocol ModelResponseTransport: HTTPTransport {
  /// The second result is true only after a WebSocket has accepted the turn.
  func openResponses(_ request: URLRequest, channel: UUID) async throws -> (response: HTTPResponse, connected: Bool)
}

/// A bounded frame on an ephemeral model relay stream. Metadata and failure
/// payloads are interpreted by the protocol using the stream.
public enum ModelRelayFrame: Sendable, Equatable {
  /// Encoded request or response metadata.
  case metadata(Data)
  /// A portion of the request or response body.
  case body(Data)
  /// The sender has finished this direction of the stream.
  case end
  /// The request was cancelled.
  case cancel
  /// Why the sender could not go on, as text a person can read.
  case failure(Data)
}

/// The first frame of a stream a computer opens: which waiting request it is
/// for. The connection's sign-in decides whether it may have it.
public struct ModelRelayHello: Codable, Sendable, Equatable {
  /// The single-use identifier of the waiting server request.
  public let reservation: String

  /// Names the waiting request.
  public init(reservation: String) { self.reservation = reservation }
}

/// A provider request's head: everything but its body.
///
/// The server signed the request, so its headers hold the login's token. The
/// stream is encrypted and only the account's own computer can open it, and
/// the head is never written to a row or a log.
public struct ModelRelayRequestHead: Codable, Sendable, Equatable {
  /// The provider's address; the computer checks it before connecting.
  public let url: String
  /// The HTTP method.
  public let method: String
  /// Every request header, the login's token included.
  public let headers: [String: String]
  /// How many seconds the provider may take to answer.
  public let timeout: Int
  /// The provider connection for a Responses stream, if one was requested.
  public let responseChannel: UUID?

  /// Describes a signed provider request.
  public init(url: String, method: String, headers: [String: String], timeout: Int, responseChannel: UUID? = nil) {
    self.url = url
    self.method = method
    self.headers = headers
    self.timeout = timeout
    self.responseChannel = responseChannel
  }
}

/// A provider response's status and headers, preceding its body frames.
public struct ModelRelayResponseHead: Codable, Sendable, Equatable {
  /// The HTTP status code.
  public let status: Int
  /// The response headers, without the provider's cookies.
  public let headers: [String: String]
  /// The connection that actually carried this answer, absent for HTTP.
  public let responseChannel: UUID?

  /// Creates response metadata, leaving cookies out.
  public init(status: Int, headers: [String: String], responseChannel: UUID? = nil) {
    self.status = status
    self.headers = headers.filter { $0.key.lowercased() != "set-cookie" }
    self.responseChannel = responseChannel
  }
}

/// An invalid or incomplete model relay frame.
public enum ModelRelayFrameError: Error, Sendable, Equatable {
  /// The peer sent an unknown frame kind.
  case unknownKind(UInt8)
  /// A frame or input block exceeds the configured bound.
  case tooLarge
  /// A frame that must have no payload carried bytes.
  case unexpectedPayload
  /// The stream ended in the middle of a frame.
  case truncated
}

/// Length-delimited framing for an ephemeral stream. A transport may split or
/// combine writes arbitrarily; callers must split input blocks at the bound.
public enum ModelRelayFraming {
  /// The largest metadata, failure, or body chunk accepted by the decoder.
  public static let maximumPayload = 64 * 1024
  /// The maximum input block accepted by one decoder call.
  public static let maximumInput = 64 * 1024

  /// Encodes one frame, refusing oversized payloads.
  public static func encode(_ frame: ModelRelayFrame) throws -> [UInt8] {
    let kind: UInt8
    let payload: Data
    switch frame {
    case .metadata(let value): kind = 1; payload = value
    case .body(let value): kind = 2; payload = value
    case .end: kind = 3; payload = Data()
    case .cancel: kind = 4; payload = Data()
    case .failure(let value): kind = 5; payload = value
    }
    guard payload.count <= maximumPayload else { throw ModelRelayFrameError.tooLarge }
    let count = UInt32(payload.count)
    return [kind, UInt8(truncatingIfNeeded: count >> 24), UInt8(truncatingIfNeeded: count >> 16),
            UInt8(truncatingIfNeeded: count >> 8), UInt8(truncatingIfNeeded: count)] + Array(payload)
  }

  /// Incrementally decodes frames while retaining at most one bounded frame.
  public struct Decoder: Sendable {
    private var header: [UInt8] = []
    private var payload: [UInt8] = []
    private var expected: Int?

    /// Creates an empty decoder for one incoming stream direction.
    public init() {}

    /// Consumes a bounded input block and returns its completed frames.
    public mutating func append(_ bytes: [UInt8]) throws -> [ModelRelayFrame] {
      guard bytes.count <= ModelRelayFraming.maximumInput else { throw ModelRelayFrameError.tooLarge }
      var frames: [ModelRelayFrame] = []
      var index = 0
      while index < bytes.count {
        if expected == nil {
          let take = min(5 - header.count, bytes.count - index)
          header.append(contentsOf: bytes[index..<(index + take)])
          index += take
          if header.count < 5 { continue }
          guard (1...5).contains(header[0]) else { throw ModelRelayFrameError.unknownKind(header[0]) }
          let size = header[1...4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
          guard size <= UInt32(ModelRelayFraming.maximumPayload) else { throw ModelRelayFrameError.tooLarge }
          let count = Int(size)
          guard (header[0] != 3 && header[0] != 4) || count == 0 else { throw ModelRelayFrameError.unexpectedPayload }
          expected = count
          if count == 0 { frames.append(complete()) }
        } else if let count = expected {
          let take = min(count - payload.count, bytes.count - index)
          payload.append(contentsOf: bytes[index..<(index + take)])
          index += take
          if payload.count == count { frames.append(complete()) }
        }
      }
      return frames
    }

    /// Confirms that EOF falls between frames.
    public func finish() throws {
      guard header.isEmpty, expected == nil, payload.isEmpty else { throw ModelRelayFrameError.truncated }
    }

    private mutating func complete() -> ModelRelayFrame {
      let data = Data(payload)
      let frame: ModelRelayFrame
      switch header[0] {
      case 1: frame = .metadata(data)
      case 2: frame = .body(data)
      case 3: frame = .end
      case 4: frame = .cancel
      default: frame = .failure(data)
      }
      header.removeAll(keepingCapacity: true)
      payload.removeAll(keepingCapacity: true)
      expected = nil
      return frame
    }
  }
}
