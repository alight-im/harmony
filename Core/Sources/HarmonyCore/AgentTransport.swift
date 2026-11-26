import Foundation
import Kten

/// A typed request sent to the Harmony agent service.
public struct AgentTurnRequest: Codable, Sendable, Equatable {
  /// The stable conversation identifier to continue.
  public var sessionID: String

  /// The user's message for this turn.
  public var userText: String

  /// An optional exact model endpoint identifier from ModelBoard.
  public var modelID: String?

  /// Creates a new user turn request.
  public init(sessionID: String, userText: String, modelID: String? = nil) {
    self.sessionID = sessionID
    self.userText = userText
    self.modelID = modelID
  }
}

/// A typed successful response from the Harmony agent service.
public struct AgentTurnResponse: Codable, Sendable {
  /// The completed turn and provider usage details.
  public var result: AgentRunResult

  /// Creates a response containing one completed turn.
  public init(result: AgentRunResult) { self.result = result }
}

/// A typed service failure returned in the Kten wire format.
public struct AgentServiceFailure: Codable, Sendable, Equatable {
  /// The machine-readable failure category.
  public var code: AgentServiceFailureCode

  /// The short human-readable detail suitable for display or logging.
  public var message: String

  /// Creates a service failure value.
  public init(code: AgentServiceFailureCode, message: String) {
    self.code = code
    self.message = message
  }
}

/// Stable failure categories shared by the Swift app and server.
public enum AgentServiceFailureCode: String, Codable, Sendable {
  /// The request body could not be decoded or validated.
  case badRequest

  /// The requested model identifier is not available on this server.
  case unknownModel

  /// No configured provider can serve a requested model.
  case unavailable

  /// The requested conversation already has a turn in progress.
  case conflict

  /// The service failed while handling the turn.
  case internalFailure
}

/// One event or terminal failure in the framed Kten agent stream.
public enum AgentStreamEnvelope: Codable, Sendable {
  /// A normal harness lifecycle update.
  case event(AgentEvent)

  /// A typed failure that ended the run.
  case failure(AgentServiceFailure)
}

/// Adds a four-byte network-order length prefix to one Kten document.
public enum KtenFrameCodec {
  /// Encodes one payload as a framed stream record.
  ///
  /// - Parameter payload: A complete Kten binary document.
  /// - Returns: Four unsigned network-order length bytes followed by the payload.
  /// - Throws: `KtenError.invalidLength` when the frame cannot fit in `UInt32`.
  public static func encode(_ payload: Data) throws -> Data {
    guard payload.count <= Int(UInt32.max) else { throw KtenError.invalidLength }
    let length = UInt32(payload.count)
    var bytes = Data([
      UInt8(truncatingIfNeeded: length >> 24),
      UInt8(truncatingIfNeeded: length >> 16),
      UInt8(truncatingIfNeeded: length >> 8),
      UInt8(truncatingIfNeeded: length),
    ])
    bytes.append(payload)
    return bytes
  }
}

/// Incrementally extracts length-prefixed Kten documents from transport chunks.
public struct KtenFrameReader: Sendable {
  /// The maximum permitted payload size for one record.
  public let maximumFrameSize: Int

  private var pendingBytes: [UInt8] = []

  /// Creates a stream reader with a bounded frame size.
  public init(maximumFrameSize: Int = 4 * 1024 * 1024) {
    self.maximumFrameSize = min(max(1, maximumFrameSize), Int(UInt32.max))
  }

  /// Adds incoming bytes and returns every complete payload now available.
  ///
  /// Partial length prefixes and payloads remain buffered for the next call.
  /// - Parameter bytes: The next transport chunk.
  /// - Returns: Complete payloads in stream order.
  /// - Throws: `KtenError.invalidLength` if a frame exceeds the configured bound.
  public mutating func append(_ bytes: some Sequence<UInt8>) throws -> [Data] {
    pendingBytes.append(contentsOf: bytes)
    var frames: [Data] = []
    while pendingBytes.count >= 4 {
      let length = (UInt32(pendingBytes[0]) << 24)
        | (UInt32(pendingBytes[1]) << 16)
        | (UInt32(pendingBytes[2]) << 8)
        | UInt32(pendingBytes[3])
      guard length > 0, length <= UInt32(maximumFrameSize) else {
        throw KtenError.invalidLength
      }
      let framedLength = 4 + Int(length)
      guard pendingBytes.count >= framedLength else { break }
      frames.append(Data(pendingBytes[4..<framedLength]))
      pendingBytes.removeFirst(framedLength)
    }
    return frames
  }

  /// Reports the number of buffered bytes that do not yet form a complete record.
  public var bufferedByteCount: Int { pendingBytes.count }
}
