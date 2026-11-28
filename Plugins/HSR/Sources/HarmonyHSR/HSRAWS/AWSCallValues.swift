// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The input of an operation that takes none.
public struct AWSNoInput: Encodable, Sendable {
  public init() {}
}

/// The output of an operation that answers nothing.
public struct AWSNoOutput: Decodable, Sendable {
  public init() {}
}

/// A Work-folder file a streamed input (S3's object body) is read from,
/// passed to the CLI as `argument` (`--body`).
public struct AWSUpload: Codable, Sendable, Equatable {
  public var argument: String
  public var file: String

  public init(argument: String, file: String) {
    self.argument = argument
    self.file = file
  }
}

/// A key of a union's or a tag's JSON object, by its wire name.
public struct AWSUnionKey: CodingKey, Sendable {
  public var stringValue: String
  public var intValue: Int? { nil }
  public init(_ name: String) { stringValue = name }
  public init?(stringValue: String) { self.stringValue = stringValue }
  public init?(intValue: Int) { nil }
}
