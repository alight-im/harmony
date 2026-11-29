import Foundation

/// Decodes a `Decodable` value from a `.klist` document: dict keys are
/// coding keys, an absent key decodes an optional as nil, numbers decode as
/// any integer or floating-point type they fit, dates and strings as
/// `String`, data as `Data`.
public struct KListDecoder: Sendable {
  public init() {}

  /// `type` from `document`.
  ///
  /// - Throws: ``KListError`` for a malformed document, or a
  ///   `DecodingError` naming the key path that does not fit `type`.
  public func decode<Value: Decodable>(_ type: Value.Type, from document: Data) throws -> Value {
    try Value(from: KListValueDecoder(value: try KListValue(document: document), codingPath: []))
  }
}

/// Decodes one ``KListValue``.
struct KListValueDecoder: Decoder {
  let value: KListValue
  let codingPath: [any CodingKey]
  var userInfo: [CodingUserInfoKey: Any] { [:] }

  func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
    guard case .dict(let entries) = value else { throw mismatch("a dict") }
    return KeyedDecodingContainer(KListKeyedContainer<Key>(entries: entries, codingPath: codingPath))
  }

  func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
    guard case .array(let elements) = value else { throw mismatch("an array") }
    return KListUnkeyedContainer(elements: elements, codingPath: codingPath)
  }

  func singleValueContainer() throws -> any SingleValueDecodingContainer { self }

  func mismatch(_ expected: String) -> DecodingError {
    .typeMismatch(Any.self, .init(codingPath: codingPath, debugDescription: "expected \(expected), found \(value)"))
  }
}

extension KListValueDecoder: SingleValueDecodingContainer {
  func decodeNil() -> Bool { false }

  func decode(_ type: Bool.Type) throws -> Bool {
    guard case .bool(let flag) = value else { throw mismatch("<true/> or <false/>") }
    return flag
  }

  func decode(_ type: String.Type) throws -> String {
    switch value {
    case .string(let text), .date(let text): return text
    default: throw mismatch("a string")
    }
  }

  func decode(_ type: Double.Type) throws -> Double {
    guard case .number(let text) = value, let number = Double(text) else { throw mismatch("a number") }
    return number
  }

  func decode(_ type: Float.Type) throws -> Float { Float(try decode(Double.self)) }

  private func integer<Integer: FixedWidthInteger>(_ type: Integer.Type) throws -> Integer {
    guard case .number(let text) = value else { throw mismatch("a number") }
    let parsed = text.hasPrefix("0x") ? Integer(text.dropFirst(2), radix: 16) : Integer(text)
    guard let parsed else { throw mismatch("a number that fits \(Integer.self)") }
    return parsed
  }

  func decode(_ type: Int.Type) throws -> Int { try integer(type) }
  func decode(_ type: Int8.Type) throws -> Int8 { try integer(type) }
  func decode(_ type: Int16.Type) throws -> Int16 { try integer(type) }
  func decode(_ type: Int32.Type) throws -> Int32 { try integer(type) }
  func decode(_ type: Int64.Type) throws -> Int64 { try integer(type) }
  func decode(_ type: UInt.Type) throws -> UInt { try integer(type) }
  func decode(_ type: UInt8.Type) throws -> UInt8 { try integer(type) }
  func decode(_ type: UInt16.Type) throws -> UInt16 { try integer(type) }
  func decode(_ type: UInt32.Type) throws -> UInt32 { try integer(type) }
  func decode(_ type: UInt64.Type) throws -> UInt64 { try integer(type) }

  func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
    if type == Data.self {
      guard case .data(let bytes) = value, let data = bytes as? Value else { throw mismatch("data") }
      return data
    }
    return try Value(from: self)
  }
}

/// A dict's entries by key.
struct KListKeyedContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
  let entries: [String: KListValue]
  let codingPath: [any CodingKey]

  var allKeys: [Key] { entries.keys.compactMap(Key.init(stringValue:)) }

  func contains(_ key: Key) -> Bool { entries[key.stringValue] != nil }

  func decodeNil(forKey key: Key) throws -> Bool { entries[key.stringValue] == nil }

  func decode<Value: Decodable>(_ type: Value.Type, forKey key: Key) throws -> Value {
    guard let value = entries[key.stringValue] else {
      throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "the klist has no \(key.stringValue)"))
    }
    return try KListValueDecoder(value: value, codingPath: codingPath + [key]).decode(type)
  }

  func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws
    -> KeyedDecodingContainer<NestedKey>
  {
    try decoder(key).container(keyedBy: type)
  }

  func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
    try decoder(key).unkeyedContainer()
  }

  func superDecoder() throws -> any Decoder { KListValueDecoder(value: .dict(entries), codingPath: codingPath) }

  func superDecoder(forKey key: Key) throws -> any Decoder { try decoder(key) }

  private func decoder(_ key: Key) throws -> KListValueDecoder {
    guard let value = entries[key.stringValue] else {
      throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "the klist has no \(key.stringValue)"))
    }
    return KListValueDecoder(value: value, codingPath: codingPath + [key])
  }
}

/// An array's elements, in order.
struct KListUnkeyedContainer: UnkeyedDecodingContainer {
  let elements: [KListValue]
  let codingPath: [any CodingKey]
  private(set) var currentIndex = 0

  init(elements: [KListValue], codingPath: [any CodingKey]) {
    self.elements = elements
    self.codingPath = codingPath
  }

  var count: Int? { elements.count }
  var isAtEnd: Bool { currentIndex >= elements.count }

  mutating func decodeNil() throws -> Bool { false }

  mutating func decode<Value: Decodable>(_ type: Value.Type) throws -> Value {
    try next().decode(type)
  }

  mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws
    -> KeyedDecodingContainer<NestedKey>
  {
    try next().container(keyedBy: type)
  }

  mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer { try next().unkeyedContainer() }

  mutating func superDecoder() throws -> any Decoder { try next() }

  private mutating func next() throws -> KListValueDecoder {
    guard !isAtEnd else {
      throw DecodingError.valueNotFound(Any.self, .init(codingPath: codingPath, debugDescription: "the array has no more elements"))
    }
    defer { currentIndex += 1 }
    return KListValueDecoder(value: elements[currentIndex], codingPath: codingPath + [KListIndex(currentIndex)])
  }
}

/// An array index in a coding path.
struct KListIndex: CodingKey {
  var stringValue: String
  var intValue: Int?

  init(_ index: Int) {
    stringValue = String(index)
    intValue = index
  }

  init?(stringValue: String) {
    self.stringValue = stringValue
    intValue = Int(stringValue)
  }

  init?(intValue: Int) { self.init(intValue) }
}
