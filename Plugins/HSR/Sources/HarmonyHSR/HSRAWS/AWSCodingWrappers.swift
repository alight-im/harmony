// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// How a tag list spells its members on the wire.
public protocol AWSKeyValueNames: Sendable {
  static var key: String { get }
  static var value: String { get }
}

/// The spellings AWS's tag lists use.
public enum AWSKeyValueSpelling {
  /// `[{"Key": …, "Value": …}]` (EC2, IAM, most services).
  public enum Pascal: AWSKeyValueNames {
    public static var key: String { "Key" }
    public static var value: String { "Value" }
  }

  /// `[{"key": …, "value": …}]`.
  public enum Camel: AWSKeyValueNames {
    public static var key: String { "key" }
    public static var value: String { "value" }
  }
}

/// AWS's tag lists (`[{Key, Value}]`) as `[String: String]`.
@propertyWrapper
public struct AWSTagList<Names: AWSKeyValueNames>: Codable, Sendable {
  public var wrappedValue: [String: String]?

  public init(wrappedValue: [String: String]?) {
    self.wrappedValue = wrappedValue
  }

  public init(from decoder: any Decoder) throws {
    var list = try decoder.unkeyedContainer()
    var tags: [String: String] = [:]
    while !list.isAtEnd {
      let entry = try list.nestedContainer(keyedBy: AWSUnionKey.self)
      tags[try entry.decode(String.self, forKey: AWSUnionKey(Names.key))] =
        try entry.decodeIfPresent(String.self, forKey: AWSUnionKey(Names.value)) ?? ""
    }
    wrappedValue = tags
  }

  public func encode(to encoder: any Encoder) throws {
    var list = encoder.unkeyedContainer()
    for (key, value) in (wrappedValue ?? [:]).sorted(by: { $0.key < $1.key }) {
      var entry = list.nestedContainer(keyedBy: AWSUnionKey.self)
      try entry.encode(key, forKey: AWSUnionKey(Names.key))
      try entry.encode(value, forKey: AWSUnionKey(Names.value))
    }
  }
}

/// EC2-style filters (`[{Name, Values}]`) as `[String: [String]]`:
/// `["instance-state-name": ["running"], "tag:team": ["web"]]`.
@propertyWrapper
public struct AWSFilterList: Codable, Sendable {
  public var wrappedValue: [String: [String]]?

  public init(wrappedValue: [String: [String]]?) {
    self.wrappedValue = wrappedValue
  }

  public init(from decoder: any Decoder) throws {
    var list = try decoder.unkeyedContainer()
    var filters: [String: [String]] = [:]
    while !list.isAtEnd {
      let entry = try list.nestedContainer(keyedBy: AWSUnionKey.self)
      filters[try entry.decode(String.self, forKey: AWSUnionKey("Name"))] =
        try entry.decodeIfPresent([String].self, forKey: AWSUnionKey("Values")) ?? []
    }
    wrappedValue = filters
  }

  public func encode(to encoder: any Encoder) throws {
    var list = encoder.unkeyedContainer()
    for (name, values) in (wrappedValue ?? [:]).sorted(by: { $0.key < $1.key }) {
      var entry = list.nestedContainer(keyedBy: AWSUnionKey.self)
      try entry.encode(name, forKey: AWSUnionKey("Name"))
      try entry.encode(values, forKey: AWSUnionKey("Values"))
    }
  }
}

/// A member that closes a cycle of structures (a structure holding, through
/// others, itself), stored indirectly so the structure has a finite size.
@propertyWrapper
public struct AWSIndirect<Value: Codable & Sendable>: Codable, Sendable {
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

// A wrapped member reads a missing key as nil and leaves nil out, as a
// plain optional does: the CLI refuses `null` for a parameter.
extension KeyedDecodingContainer {
  public func decode<Names>(_ type: AWSTagList<Names>.Type, forKey key: Key) throws -> AWSTagList<Names> {
    try decodeIfPresent(type, forKey: key) ?? AWSTagList(wrappedValue: nil)
  }

  public func decode(_ type: AWSFilterList.Type, forKey key: Key) throws -> AWSFilterList {
    try decodeIfPresent(type, forKey: key) ?? AWSFilterList(wrappedValue: nil)
  }

  public func decode<Value>(_ type: AWSIndirect<Value>.Type, forKey key: Key) throws -> AWSIndirect<Value> {
    try decodeIfPresent(type, forKey: key) ?? AWSIndirect(wrappedValue: nil)
  }
}

extension KeyedEncodingContainer {
  public mutating func encode<Names>(_ value: AWSTagList<Names>, forKey key: Key) throws {
    try encodeIfPresent(value.wrappedValue == nil ? nil : value, forKey: key)
  }

  public mutating func encode(_ value: AWSFilterList, forKey key: Key) throws {
    try encodeIfPresent(value.wrappedValue == nil ? nil : value, forKey: key)
  }

  public mutating func encode<Value>(_ value: AWSIndirect<Value>, forKey key: Key) throws {
    try encodeIfPresent(value.wrappedValue == nil ? nil : value, forKey: key)
  }
}
