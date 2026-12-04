import Foundation
import Logging
import KwiftDB

/// Byte-level key parsing and surgery for the keyspace migration. Everything
/// here is encoding-agnostic: components are read as stored and written as
/// stored, shifted by the exact exponent delta the migration needs.
enum KeyspaceKeyBytes {
  /// Parses one component at `index`. Returns the component, the raw byte
  /// range it spans, and the index after it.
  static func component(_ key: [UInt8], at index: Int) throws -> (RawKeyComponent, end: Int) {
    guard index < key.count else { throw KwiftDBError.corruptStorage("key component beyond end") }
    let tag = key[index]
    switch tag {
    case 1: return (.null, index + 1)
    case 2: return (.falseValue, index + 1)
    case 3: return (.trueValue, index + 1)
    case 17: return (.zero, index + 1)
    case 16, 18:
      let negative = tag == 16
      func body(_ byte: UInt8) -> UInt8 { negative ? 255 - byte : byte }
      guard index + 3 < key.count else { throw KwiftDBError.corruptStorage("short number key") }
      let biased = UInt16(body(key[index + 1])) << 8 | UInt16(body(key[index + 2]))
      var digits = ""
      var position = index + 3
      while position < key.count, body(key[position]) != 0 {
        digits += String(body(key[position]) - 1)
        position += 1
      }
      guard position < key.count else { throw KwiftDBError.corruptStorage("unterminated number key") }
      return (.number(RawKeyNumber(biasedStored: biased, digits: digits, negative: negative)), position + 1)
    case 32, 48:
      var bytes: [UInt8] = []
      var position = index + 1
      while position + 1 < key.count {
        if key[position] == 0, key[position + 1] == 1 {
          let component: RawKeyComponent = tag == 32
            ? .text(String(bytes: bytes, encoding: .utf8) ?? "")
            : .blob
          return (component, position + 2)
        }
        if key[position] == 0 {
          bytes.append(0)
          position += 2
        } else {
          bytes.append(key[position])
          position += 1
        }
      }
      throw KwiftDBError.corruptStorage("unterminated text key")
    default:
      throw KwiftDBError.corruptStorage("unknown key tag \(tag)")
    }
  }

  /// Every component of a key.
  static func components(of key: [UInt8]) throws -> [RawKeyComponent] {
    var components: [RawKeyComponent] = []
    var index = 0
    while index < key.count {
      let (component, end) = try component(key, at: index)
      components.append(component)
      index = end
    }
    return components
  }

  /// Encodes one component exactly as the specification does, with every
  /// number's exponent shifted by `shift` — the migration's only transformation.
  static func encode(_ component: RawKeyComponent, exponentShift shift: Int) throws -> [UInt8] {
    switch component {
    case .null: return [1]
    case .falseValue: return [2]
    case .trueValue: return [3]
    case .zero: return [17]
    case .number(let number):
      let tag: UInt8 = number.negative ? 16 : 18
      let shifted = Int32(number.biasedStored) + Int32(shift)
      guard (0...65_535).contains(shifted) else {
        throw KwiftDBError.unsupportedKeyValue("shifted exponent is outside the two-byte key range")
      }
      let stored = UInt16(shifted)
      func body(_ byte: UInt8) -> UInt8 { number.negative ? 255 - byte : byte }
      var bytes: [UInt8] = [tag, body(UInt8(stored >> 8)), body(UInt8(stored & 0xff))]
      for digit in number.digits {
        guard let value = digit.wholeNumberValue else { throw KwiftDBError.corruptStorage("non-digit in number key") }
        bytes.append(body(UInt8(value) + 1))
      }
      bytes.append(body(0))
      return bytes
    case .text(let text):
      var bytes: [UInt8] = [32]
      for byte in Array(text.utf8) {
        if byte == 0 { bytes.append(contentsOf: [0, 255]) } else { bytes.append(byte) }
      }
      bytes.append(contentsOf: [0, 1])
      return bytes
    case .blob:
      // Blob components are not re-encoded byte-precisely here; keys Harmony
      // writes carry text, numbers and zero only.
      throw KwiftDBError.unsupportedKeyValue("blob key components are not migrated")
    }
  }

  /// Re-encodes a key with every number's exponent shifted by `shift`.
  static func encode(_ components: [RawKeyComponent], exponentShift shift: Int) throws -> [UInt8] {
    var bytes: [UInt8] = []
    for component in components { bytes.append(contentsOf: try encode(component, exponentShift: shift)) }
    return bytes
  }

  /// The index just past the component at `index`, accepting exactly the
  /// bytes ``component(_:at:)`` accepts, without building the component:
  /// the migration checks millions of keys and needs only where each
  /// component ends.
  static func end(ofComponentIn key: [UInt8], at index: Int) throws -> Int {
    guard index < key.count else { throw KwiftDBError.corruptStorage("key component beyond end") }
    switch key[index] {
    case 1, 2, 3, 17:
      return index + 1
    case 16, 18:
      let terminator: UInt8 = key[index] == 16 ? 255 : 0
      guard index + 3 < key.count else { throw KwiftDBError.corruptStorage("short number key") }
      var position = index + 3
      while position < key.count, key[position] != terminator { position += 1 }
      guard position < key.count else { throw KwiftDBError.corruptStorage("unterminated number key") }
      return position + 1
    case 32, 48:
      var position = index + 1
      while position + 1 < key.count {
        if key[position] == 0 {
          if key[position + 1] == 1 { return position + 2 }
          position += 2
        } else {
          position += 1
        }
      }
      throw KwiftDBError.corruptStorage("unterminated text key")
    default:
      throw KwiftDBError.corruptStorage("unknown key tag \(key[index])")
    }
  }

  /// Whether every component of `key` parses, as ``components(of:)`` would
  /// find, without building them.
  static func isWellFormed(_ key: [UInt8]) -> Bool {
    var index = 0
    do {
      while index < key.count { index = try end(ofComponentIn: key, at: index) }
    } catch {
      // A key that does not parse is reported as not numeric, never moved.
      Logger(label: "harmony.keyspace-migration").debug("a key did not parse", metadata: ["error": "\(error)"])
      return false
    }
    return true
  }

  /// `key` with every number's biased exponent shifted by `shift`, every
  /// other byte unchanged: the same bytes ``encode(_:exponentShift:)`` makes
  /// of ``components(of:)``, by copying instead of decoding and re-encoding.
  ///
  /// The shift is a bijection on keys whose exponents stay in range: each
  /// component maps to exactly one component of the same length, and
  /// components delimit themselves, so two different keys never shift to
  /// the same key, and the order of keys is kept.
  ///
  /// - Throws: When a component does not parse, a number holds a byte that
  ///   is not a digit, a shifted exponent leaves the two-byte range, or the
  ///   key holds a blob component, which Harmony keys never do.
  static func shiftingExponents(of key: [UInt8], by shift: Int) throws -> [UInt8] {
    var shifted = key
    var index = 0
    while index < key.count {
      let end = try end(ofComponentIn: key, at: index)
      switch key[index] {
      case 16, 18:
        let negative = key[index] == 16
        func body(_ byte: UInt8) -> UInt8 { negative ? 255 - byte : byte }
        let biased = Int(body(key[index + 1])) << 8 | Int(body(key[index + 2]))
        let moved = biased + shift
        guard (0...65_535).contains(moved) else {
          throw KwiftDBError.unsupportedKeyValue("shifted exponent is outside the two-byte key range")
        }
        shifted[index + 1] = body(UInt8(moved >> 8))
        shifted[index + 2] = body(UInt8(moved & 0xff))
        for position in (index + 3)..<(end - 1) where !(1...10).contains(body(key[position])) {
          throw KwiftDBError.corruptStorage("non-digit in number key")
        }
      case 48:
        throw KwiftDBError.unsupportedKeyValue("blob key components are not migrated")
      default:
        break
      }
      index = end
    }
    return shifted
  }
}
