import HSRAppPackage

/// Writes the Swift source of a script module from an App's script
/// interface (PLUGIN_ARCHITECTURE.md, Script interfaces): thin clients
/// whose every function sends its request to the App's plugin with
/// `HSRRemoteCall.call`, and the data types they take and answer. The App
/// ships no code for scripts; each computer writes and compiles this.
public struct HSRScriptModuleSource: Sendable {
  public let interface: HSRScriptInterface
  /// The group whose module this is; nil for the App's own module.
  public let group: String?
  /// The names a script uses, when only what it uses is written: a group's
  /// functions it calls and the types they and it need. A group can hold
  /// thousands of functions (EC2), and compiling them all for one call took
  /// minutes and overflowed WebAssembly's function table, so a group's
  /// module holds only those (PLUGIN_ARCHITECTURE.md, Modules on each
  /// computer). Nil writes everything; the App's own module is always whole.
  public let uses: Set<String>?

  public init(interface: HSRScriptInterface, group: String? = nil, uses: Set<String>? = nil) {
    self.interface = interface
    self.group = group
    self.uses = group == nil ? nil : uses
  }

  /// The identifiers in a script's `source`: what ``uses`` takes.
  public static func identifiers(in source: String) -> Set<String> {
    Set(source.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init))
  }

  /// The functions this module holds.
  var functions: [HSRScriptInterface.Function] {
    let all = interface.functions(in: group)
    guard let uses else { return all }
    return all.filter { uses.contains(Self.bare($0.name)) }
  }

  /// The data types this module holds.
  var types: [HSRScriptInterface.DataType] {
    guard let uses else { return interface.types.filter { $0.group == group } }
    return interface.types(in: group, for: functions, naming: uses)
  }

  /// The module's name: `HSRCairn`, or `HSRAWSEC2` for a group.
  public var moduleName: String {
    group.map { interface.module + $0 } ?? interface.module
  }

  /// The modules it imports beyond `HarmonyHSR`: a group's module builds
  /// on its App's, whose types it uses.
  public var dependencies: [String] { group == nil ? [] : [interface.module] }

  /// The module's whole source.
  public var source: String {
    var out = """
      // Written by Harmony from the script interface of the App module \(interface.module); do not edit.
      import HarmonyHSR
      #if canImport(FoundationEssentials)
        import FoundationEssentials
      #else
        import Foundation
      #endif

      """
    if group != nil { out += "@_exported import \(interface.module)\n" }
    out += "\n"
    let namespace = group ?? interface.module
    let summary = group.flatMap { name in interface.groups.first { $0.name == name }?.summary }
    out += Self.documentation(summary ?? "The functions of the App module \(interface.module).", indent: "")
    out += group == nil ? "public enum \(namespace) {}\n\n" : "public enum \(namespace): HSRToolGroup {}\n\n"

    let functions = self.functions
    for owner in Self.ordered(functions.map(\.namespace)) {
      out += "extension \(owner) {\n"
      for function in functions where function.namespace == owner { out += Self.emit(function) }
      out += "}\n\n"
    }
    for type in types {
      let parts = type.name.split(separator: ".")
      let name = String(parts.last ?? "")
      let parent = parts.dropLast().joined(separator: ".")
      if parent.isEmpty {
        out += Self.emit(type, name: name, indent: "") + "\n"
      } else {
        out += "extension \(parent) {\n" + Self.emit(type, name: name, indent: "  ") + "}\n\n"
      }
    }
    return out
  }

  // MARK: - Functions

  static func emit(_ function: HSRScriptInterface.Function) -> String {
    var out = documentation(function.description, indent: "  ")
    let parameters = function.parameters.map(\.declaration).joined(separator: ", ")
    out += "  public static func \(function.name)(\(parameters))"
    out += function.isAsync ? " async throws" : " throws"
    if let returns = function.returns { out += " -> \(returns)" }
    out += " {\n    "
    out += function.returns == nil ? "_ = try " : "try "
    out += "HSRRemoteCall.call(plugin: \"\(function.plugin)\", operation: \"\(function.operation)\", "
    out += "request: \(function.request), on: \(function.machine ?? "nil"), as: \(function.returns ?? "HSRNoAnswer").self)\n"
    out += "  }\n\n"
    return out
  }

  // MARK: - Types

  static func emit(_ type: HSRScriptInterface.DataType, name: String, indent: String) -> String {
    var out = documentation(type.description, indent: indent)
    let inner = indent + "  "
    switch type.kind {
    case .structure(let fields):
      out += "\(indent)public struct \(name): \(conformances(["Codable", "Sendable"], type)) {\n"
      for field in fields {
        out += documentation(field.description, indent: inner)
        out += "\(inner)\(field.isIndirect ? "@HSRIndirect " : "")public var \(field.name): \(field.type)\n"
      }
      let parameters = fields.map { field -> String in
        let value = field.defaultValue ?? (field.type.hasSuffix("?") ? "nil" : nil)
        return "\(field.name): \(field.type)" + (value.map { " = \($0)" } ?? "")
      }
      out += "\n\(inner)public init(\(parameters.joined(separator: ", "))) {\n"
      for field in fields { out += "\(inner)  self.\(field.name) = \(field.name)\n" }
      out += "\(inner)}\n"
      out += codingKeys(fields, indent: inner)
      out += "\(indent)}\n"
    case .request(let fields):
      out += "\(indent)public struct \(name): \(conformances(["HSRRequest"], type)) {\n"
      for field in fields {
        out += documentation(field.description, indent: inner)
        out += "\(inner)public var \(field.name): \(field.type) = \(field.defaultValue ?? "nil")\n"
      }
      // `init()` and a modifier per field, never a memberwise initializer:
      // its labels would have to come in order (PLUGIN_ARCHITECTURE.md,
      // Order-free calls).
      out += "\n\(inner)public init() {}\n"
      for field in fields {
        // An optional field's modifier takes the value itself: `.sdk("x")`.
        let value = field.type.hasSuffix("?") ? String(field.type.dropLast()) : field.type
        out += "\n\(inner)/// This request with `\(bare(field.name))` set to `value`.\n"
        out += "\(inner)public func \(field.name)(_ value: \(value)) -> Self {\n"
        out += "\(inner)  var copy = self\n\(inner)  copy.\(field.name) = value\n\(inner)  return copy\n\(inner)}\n"
      }
      out += codingKeys(fields, indent: inner)
      out += "\(indent)}\n"
    case .enumeration(let rawType, let cases):
      out += "\(indent)public enum \(name): \(conformances([rawType, "Codable", "Sendable"], type)) {\n"
      for item in cases {
        out += documentation(item.description, indent: inner)
        out += "\(inner)case \(item.name) = \(item.rawValue)\n"
      }
      out += "\(indent)}\n"
    case .stringValue(let cases):
      out += "\(indent)public struct \(name): \(conformances(["Codable", "Sendable", "Hashable", "RawRepresentable", "ExpressibleByStringLiteral"], type)) {\n"
      out += "\(inner)public let rawValue: String\n"
      out += "\(inner)public init(rawValue: String) { self.rawValue = rawValue }\n"
      out += "\(inner)public init(stringLiteral value: String) { rawValue = value }\n"
      out += "\(inner)public init(from decoder: any Decoder) throws { rawValue = try decoder.singleValueContainer().decode(String.self) }\n"
      out += "\(inner)public func encode(to encoder: any Encoder) throws {\n"
      out += "\(inner)  var container = encoder.singleValueContainer()\n\(inner)  try container.encode(rawValue)\n\(inner)}\n"
      for item in cases {
        out += documentation(item.description, indent: inner)
        out += "\(inner)public static let \(item.name) = Self(rawValue: \(item.rawValue))\n"
      }
      out += "\(indent)}\n"
    case .union(let fields):
      out += "\(indent)public indirect enum \(name): \(conformances(["Codable", "Sendable"], type)) {\n"
      for field in fields {
        out += documentation(field.description, indent: inner)
        out += "\(inner)case \(field.name)(\(field.type)\(field.defaultValue.map { " = \($0)" } ?? ""))\n"
      }
      out += "\(inner)/// A value under a key this version of the interface does not know.\n"
      out += "\(inner)case unknown(String)\n\n"
      out += "\(inner)public init(from decoder: any Decoder) throws {\n"
      out += "\(inner)  let container = try decoder.container(keyedBy: HSRCodingKey.self)\n"
      for field in fields {
        let key = field.key ?? bare(field.name)
        out += "\(inner)  if let value = try container.decodeIfPresent(\(field.type).self, forKey: HSRCodingKey(\"\(key)\")) {\n"
        out += "\(inner)    self = .\(field.name)(value)\n\(inner)    return\n\(inner)  }\n"
      }
      out += "\(inner)  self = .unknown(container.allKeys.first?.stringValue ?? \"\")\n\(inner)}\n\n"
      out += "\(inner)public func encode(to encoder: any Encoder) throws {\n"
      out += "\(inner)  var container = encoder.container(keyedBy: HSRCodingKey.self)\n"
      out += "\(inner)  switch self {\n"
      for field in fields {
        out += "\(inner)  case .\(field.name)(let value): try container.encode(value, forKey: HSRCodingKey(\"\(field.key ?? bare(field.name))\"))\n"
      }
      out += "\(inner)  case .unknown(let key):\n"
      out += "\(inner)    throw EncodingError.invalidValue(key, .init(codingPath: [], debugDescription: \"\\(key) is not a known case\"))\n"
      out += "\(inner)  }\n\(inner)}\n"
      out += "\(indent)}\n"
    }
    return out
  }

  /// The `CodingKeys` of `fields` when one is encoded under another name.
  private static func codingKeys(_ fields: [HSRScriptInterface.Field], indent: String) -> String {
    guard fields.contains(where: { $0.key != nil }) else { return "" }
    var out = "\n\(indent)enum CodingKeys: String, CodingKey {\n"
    for field in fields { out += "\(indent)  case \(field.name) = \"\(field.key ?? bare(field.name))\"\n" }
    return out + "\(indent)}\n"
  }

  /// `Codable, Sendable` and the type's own conformances, once each.
  private static func conformances(_ base: [String], _ type: HSRScriptInterface.DataType) -> String {
    var all = base
    for name in type.conformances where !all.contains(name) { all.append(name) }
    return all.joined(separator: ", ")
  }

  // MARK: - Helpers

  /// A name without its backticks: what it is encoded as.
  private static func bare(_ name: String) -> String {
    name.hasPrefix("`") && name.hasSuffix("`") ? String(name.dropFirst().dropLast()) : name
  }

  /// `text` as `///` lines, at most about 100 columns; control characters
  /// become spaces, so text never leaves its comment.
  static func documentation(_ text: String, indent: String) -> String {
    let flat = String(text.unicodeScalars.map { $0.value < 0x20 ? " " : Character($0) })
    guard !flat.trimmingCharacters(in: .whitespaces).isEmpty else { return "" }
    var lines: [String] = []
    var line = ""
    for word in flat.split(separator: " ") {
      if !line.isEmpty, line.count + word.count + 1 > 96 - indent.count {
        lines.append(line)
        line = ""
      }
      line += (line.isEmpty ? "" : " ") + word
    }
    if !line.isEmpty { lines.append(line) }
    return lines.map { "\(indent)/// \($0)\n" }.joined()
  }

  /// The distinct values of `names`, in first-seen order.
  private static func ordered(_ names: [String]) -> [String] {
    var seen: Set<String> = []
    return names.filter { seen.insert($0).inserted }
  }
}
