// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// What the script modules Harmony writes from App interfaces build on
/// (PLUGIN_ARCHITECTURE.md, Script interfaces).
///
/// A public type conforming to `HSRToolGroup` in an App's declared script
/// API is a group: its functions are listed, searched, loaded and compiled
/// as one unit, in a module of their own.
public protocol HSRToolGroup {}

/// The answer of a function that answers nothing: whatever the plugin sends.
public struct HSRNoAnswer: Codable, Sendable, Equatable {
  public init() {}
  public init(from decoder: any Decoder) throws {}
  public func encode(to encoder: any Encoder) throws {
    _ = encoder.container(keyedBy: HSRCodingKey.self)
  }
}

/// A coding key by its text: a union's case keys.
public struct HSRCodingKey: CodingKey, Sendable, Hashable {
  public var stringValue: String
  public var intValue: Int? { nil }

  public init(_ stringValue: String) { self.stringValue = stringValue }
  public init?(stringValue: String) { self.stringValue = stringValue }
  public init?(intValue: Int) { nil }
}

/// An optional field stored boxed, for a data type that contains itself.
/// A missing key decodes as nil and nil is left out, as for a plain optional.
@propertyWrapper
public struct HSRIndirect<Value: Codable & Sendable>: Codable, Sendable {
  private indirect enum Storage: Sendable {
    case value(Value)
    case none
  }

  private var storage: Storage

  public var wrappedValue: Value? {
    get {
      if case .value(let value) = storage { return value }
      return nil
    }
    set { storage = newValue.map { .value($0) } ?? .none }
  }

  public init(wrappedValue: Value?) {
    storage = wrappedValue.map { .value($0) } ?? .none
  }

  public init(from decoder: any Decoder) throws {
    storage = .value(try Value(from: decoder))
  }

  public func encode(to encoder: any Encoder) throws {
    try wrappedValue.encode(to: encoder)
  }
}

extension KeyedDecodingContainer {
  public func decode<Value>(_ type: HSRIndirect<Value>.Type, forKey key: Key) throws -> HSRIndirect<Value> {
    try decodeIfPresent(type, forKey: key) ?? HSRIndirect(wrappedValue: nil)
  }
}

extension KeyedEncodingContainer {
  public mutating func encode<Value>(_ value: HSRIndirect<Value>, forKey key: Key) throws {
    try encodeIfPresent(value.wrappedValue == nil ? nil : value, forKey: key)
  }
}

extension HSRIndirect: Equatable where Value: Equatable {
  public static func == (left: Self, right: Self) -> Bool { left.wrappedValue == right.wrappedValue }
}

extension HSRIndirect: Hashable where Value: Hashable {
  public func hash(into hasher: inout Hasher) { hasher.combine(wrappedValue) }
}
