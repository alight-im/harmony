/// Reads the value text of one V1 log line (`kten_from_text` in `Core/src/kten_text.cpp`).
///
/// Works on bytes, as V1 does. The grammar: `"text"` with `\n \r \t \" \\`
/// escapes, integers, floats, `0x…` bytes, `true`/`false`, `.None`, lists
/// `[a, b]` (a trailing comma is allowed), objects `Tag { name: value, … }`
/// and variants `.Name(a, b)`. Anything else, or text left over, is a failure.
struct LegacyTextParser {
  private let bytes: [UInt8]
  private var at = 0
  private var failed = false
  private var depth = 0
  /// True when some text was not valid UTF-8 and was read with replacement characters.
  private(set) var lossy = false

  private init(_ bytes: [UInt8]) { self.bytes = bytes }

  /// Parses `text`, or answers nil when it is not a whole, well-formed value.
  /// `lossy` says whether invalid UTF-8 was replaced.
  static func parse(_ text: ArraySlice<UInt8>) -> (value: LegacyValue, lossy: Bool)? {
    var parser = LegacyTextParser(Array(text))
    let value = parser.value()
    parser.skipSpace()
    guard !parser.failed, parser.at == parser.bytes.count else { return nil }
    return (value, parser.lossy)
  }

  private func peek() -> UInt8 { at < bytes.count ? bytes[at] : 0 }

  private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
  private static func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
  private static func isIdent(_ byte: UInt8) -> Bool {
    isDigit(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte == 0x5F
  }

  private static func hexValue(_ byte: UInt8) -> Int? {
    switch byte {
    case 0x30...0x39: Int(byte) - 0x30
    case 0x61...0x66: Int(byte) - 0x61 + 10
    case 0x41...0x46: Int(byte) - 0x41 + 10
    default: nil
    }
  }

  private mutating func skipSpace() {
    while at < bytes.count, Self.isSpace(bytes[at]) { at += 1 }
  }

  private mutating func eat(_ byte: UInt8) -> Bool {
    skipSpace()
    guard peek() == byte, at < bytes.count else { return false }
    at += 1
    return true
  }

  private mutating func ident() -> String {
    let start = at
    while at < bytes.count, Self.isIdent(bytes[at]) { at += 1 }
    return String(decoding: bytes[start..<at], as: UTF8.self)
  }

  private mutating func string() -> String {
    at += 1
    var out: [UInt8] = []
    while at < bytes.count {
      let byte = bytes[at]
      at += 1
      if byte == 0x22 { return decode(out) }
      guard byte == 0x5C else {
        out.append(byte)
        continue
      }
      let escaped = peek()
      at += 1
      switch escaped {
      case UInt8(ascii: "n"): out.append(0x0A)
      case UInt8(ascii: "r"): out.append(0x0D)
      case UInt8(ascii: "t"): out.append(0x09)
      case 0x22, 0x5C: out.append(escaped)
      default:
        failed = true
        return decode(out)
      }
    }
    failed = true
    return decode(out)
  }

  private mutating func decode(_ raw: [UInt8]) -> String {
    if let text = String(validating: raw, as: UTF8.self) { return text }
    lossy = true
    return String(decoding: raw, as: UTF8.self)
  }

  private mutating func number() -> LegacyValue {
    let start = at
    if peek() == 0x2D { at += 1 }
    if at + 1 < bytes.count, bytes[at] == 0x30, bytes[at + 1] == 0x78 {
      at += 2
      var raw: [UInt8] = []
      while let high = Self.hexValue(peek()), at < bytes.count {
        at += 1
        guard let low = Self.hexValue(peek()), at < bytes.count else {
          failed = true
          return .null
        }
        at += 1
        raw.append(UInt8(high * 16 + low))
      }
      return .bytes(raw)
    }
    var real = false
    while at < bytes.count {
      let byte = bytes[at]
      if byte == 0x2E || byte == 0x65 || byte == 0x45 || ((byte == 0x2B || byte == 0x2D) && real) {
        real = true
      } else if !Self.isDigit(byte) {
        break
      }
      at += 1
    }
    let digits = String(decoding: bytes[start..<at], as: UTF8.self)
    if real {
      guard let value = Double(digits) else {
        failed = true
        return .float(0)
      }
      return .float(value)
    }
    guard let value = Int64(digits) else {
      failed = true
      return .int(0)
    }
    return .int(value)
  }

  private mutating func fields(tag: String) -> LegacyValue {
    var fields: [LegacyField] = []
    while !failed {
      if eat(0x7D) { return .object(tag: tag, fields: fields) }
      skipSpace()
      let name = ident()
      if name.isEmpty || !eat(0x3A) {
        failed = true
        break
      }
      fields.append(LegacyField(name: name, value: value()))
      if !eat(0x2C) {
        if !eat(0x7D) { failed = true }
        return .object(tag: tag, fields: fields)
      }
    }
    return .object(tag: tag, fields: fields)
  }

  private mutating func value() -> LegacyValue {
    depth += 1
    defer { depth -= 1 }
    if depth > 256 {
      failed = true
      return .null
    }
    return readValue()
  }

  private mutating func readValue() -> LegacyValue {
    skipSpace()
    let byte = peek()
    if byte == 0x22, at < bytes.count { return .text(string()) }
    if byte == 0x5B, at < bytes.count {
      at += 1
      var items: [LegacyValue] = []
      if eat(0x5D) { return .list(items) }
      while !failed {
        items.append(value())
        if !eat(0x2C) {
          if !eat(0x5D) { failed = true }
          return .list(items)
        }
        if eat(0x5D) { return .list(items) }
      }
      return .list(items)
    }
    if byte == 0x7B, at < bytes.count {
      at += 1
      return fields(tag: "")
    }
    if byte == 0x2E, at < bytes.count {
      at += 1
      let name = ident()
      if name.isEmpty {
        failed = true
        return .null
      }
      var payload: [LegacyValue] = []
      if eat(0x28) {
        while !failed, !eat(0x29) {
          payload.append(value())
          if !eat(0x2C) {
            if !eat(0x29) { failed = true }
            break
          }
        }
      }
      if name == "None", payload.isEmpty { return .null }
      return .variant(name: name, payload: payload)
    }
    if at < bytes.count, byte == 0x2D || Self.isDigit(byte) { return number() }
    let name = ident()
    if name == "true" || name == "false" { return .bool(name == "true") }
    if name.isEmpty || !eat(0x7B) {
      failed = true
      return .null
    }
    return fields(tag: name)
  }
}
