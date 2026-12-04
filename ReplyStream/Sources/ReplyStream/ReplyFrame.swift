import Foundation

/// The bytes of one event, on the wire and in the server's journal:
/// `length (4) | kind (1) | payload`, lengths big-endian.
public enum ReplyFrame {
  /// The largest payload either side accepts.
  public static let payloadLimit = 1 << 22

  enum Kind: UInt8 {
    case text = 0, thinking = 1, parts = 2, finished = 3, failed = 4
    /// Sent while nothing happens, so a dead connection is noticed.
    case heartbeat = 5
  }

  public static func encode(_ event: ReplyEvent) -> Data {
    switch event {
    case .text(let text): frame(.text, Data(text.utf8))
    case .thinking(let text): frame(.thinking, Data(text.utf8))
    case .parts(let parts): frame(.parts, parts)
    case .ended(nil): frame(.finished, Data())
    case .ended(let failure?): frame(.failed, Data(failure.utf8))
    }
  }

  public static var heartbeat: Data { frame(.heartbeat, Data()) }

  private static func frame(_ kind: Kind, _ payload: Data) -> Data {
    var data = Data(capacity: payload.count + 5)
    withUnsafeBytes(of: UInt32(payload.count).bigEndian) { data.append(contentsOf: $0) }
    data.append(kind.rawValue)
    data.append(payload)
    return data
  }

  /// Takes whole frames from the front of `buffer`, leaving a partial one.
  /// Heartbeats are consumed and not returned.
  public static func decode(_ buffer: inout Data) throws(ReplyStreamError) -> [ReplyEvent] {
    var events: [ReplyEvent] = []
    var offset = buffer.startIndex
    while buffer.endIndex - offset >= 5 {
      let length = buffer[offset..<offset + 4].reduce(0) { $0 << 8 | Int($1) }
      guard length <= payloadLimit else { throw .malformed("a frame of \(length) bytes") }
      guard buffer.endIndex - offset >= 5 + length else { break }
      guard let kind = Kind(rawValue: buffer[offset + 4]) else { throw .malformed("an unknown frame kind \(buffer[offset + 4])") }
      let payload = Data(buffer[(offset + 5)..<(offset + 5 + length)])
      offset += 5 + length
      switch kind {
      case .text: events.append(.text(String(decoding: payload, as: UTF8.self)))
      case .thinking: events.append(.thinking(String(decoding: payload, as: UTF8.self)))
      case .parts: events.append(.parts(payload))
      case .finished: events.append(.ended(failure: nil))
      case .failed: events.append(.ended(failure: String(decoding: payload, as: UTF8.self)))
      case .heartbeat: break
      }
    }
    buffer = Data(buffer[offset...])
    return events
  }
}

/// Why a reply cannot be written or followed. The description names no
/// message content.
public enum ReplyStreamError: Error, Equatable, CustomStringConvertible {
  /// No such reply is being written for this account: it ended long enough
  /// ago to be read from the message itself, or never existed.
  case unknownReply
  case replyExists
  case replyEnded
  case tooLarge
  /// Another write of the same reply has not finished.
  case replyBusy
  /// Too few servers of the group kept the events.
  case noMajority
  /// The sender was replaced by a leader of a later term.
  case staleLeader
  case malformed(String)
  case refused(status: Int)

  public var description: String {
    switch self {
    case .unknownReply: "no reply of that name is being written"
    case .replyExists: "a reply of that name is already being written"
    case .replyEnded: "the reply has ended"
    case .tooLarge: "the reply is over the size a stream carries"
    case .replyBusy: "an earlier write of the reply has not finished"
    case .noMajority: "too few servers kept the reply to show it"
    case .staleLeader: "a newer leader has taken over"
    case .malformed(let reason): "the reply stream is malformed: \(reason)"
    case .refused(let status): "the server refused the reply stream with status \(status)"
    }
  }
}
