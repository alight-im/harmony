// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// A string AWS gives meaning to: an identifier (`InstanceID`) or a value
/// of an AWS enumeration (`InstanceType.t3Micro`). Enumerations are open:
/// AWS adds values, so any string decodes, and the known ones are constants.
public protocol AWSStringValue: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral,
  CustomStringConvertible where RawValue == String
{
  init(rawValue: String)
}

extension AWSStringValue {
  public init(stringLiteral value: String) { self.init(rawValue: value) }
  public var description: String { rawValue }
}
