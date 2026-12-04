// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
import Kten

/// The encoding of everything HSR's calls carry (PLUGIN_ARCHITECTURE.md, HSR
/// and Work): host requests and answers, their payloads, App plugin requests
/// and the answers a forwarded call stores. It is Kten, the typed binary
/// encoding the rest of Harmony uses; JSON is only for services outside
/// Harmony.
///
/// Scripts, App plugins and Helpers, the tunnel agent's host and the server
/// all encode and decode with it, so both ends of a call agree.
public enum HSRWire {
  /// `value`'s bytes on HSR's wire.
  ///
  /// - Throws: Kten's error for a value it cannot encode.
  public static func encode<Value: Encodable>(_ value: Value) throws -> Data {
    try KtenEncoder().encode(value)
  }

  /// The value of `type` in `bytes` read from HSR's wire.
  ///
  /// - Throws: Kten's error for bytes that are not a Kten document, or a
  ///   decoding error for a document that is not a `type`.
  public static func decode<Value: Decodable>(_ type: Value.Type, from bytes: Data) throws -> Value {
    try KtenDecoder().decode(type, from: bytes)
  }

  /// Whether `bytes` start as a document of HSR's wire does. The answer of an
  /// App built for another encoding does not.
  static func isDocument(_ bytes: Data) -> Bool { bytes.starts(with: marker) }

  /// What every Kten document starts with.
  private static let marker = Array("KTEN".utf8)

  /// An HSR answer (``HSRHostResponse``) that carries only `message` as its
  /// error, written without the encoder: for an entry point that must
  /// answer with bytes after the encoder itself failed.
  ///
  /// The bytes are Kten's binary document for `{"error": message}`: the
  /// marker `KTEN`, version 1, an object (tag 9) of one member, the key
  /// `error` and a string (tag 6), each length a base-128 varint.
  public static func failureDocument(_ message: String) -> Data {
    var bytes: [UInt8] = marker + [1, 9]
    appendLength(1, to: &bytes)
    let key = Array("error".utf8)
    appendLength(key.count, to: &bytes)
    bytes += key
    bytes.append(6)
    let text = Array(message.utf8)
    appendLength(text.count, to: &bytes)
    bytes += text
    return Data(bytes)
  }

  /// Writes `length` as Kten's unsigned base-128 varint, low group first.
  private static func appendLength(_ length: Int, to bytes: inout [UInt8]) {
    var value = UInt64(length)
    while value >= 0x80 {
      bytes.append(UInt8(truncatingIfNeeded: value) | 0x80)
      value >>= 7
    }
    bytes.append(UInt8(value))
  }
}
