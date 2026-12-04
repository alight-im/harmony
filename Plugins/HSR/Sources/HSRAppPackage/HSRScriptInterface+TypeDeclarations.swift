#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

extension HSRScriptInterface {
  /// The declarations of the data types `function`'s header names, and of the
  /// types their fields name in turn, at most `limit` of them: what a model
  /// needs to read a result or build an argument without guessing field names
  /// (`Lightsail.Instance` has `publicIpAddress`, not AWS's spelling of it).
  /// Each is Swift-shaped, one field or case per line.
  public func typeDeclarations(for function: Function, limit: Int = 12) -> [String] {
    var queue = Self.typeNames(in: function.header)
    var seen: Set<String> = []
    var declarations: [String] = []
    // A header names its own module's types: several of an App's groups may
    // each have a type of the same name (EC2 and Auto Scaling an `Instance`).
    let own = types.filter { $0.group == function.group }
    while !queue.isEmpty, declarations.count < limit {
      let name = queue.removeFirst()
      guard let type = Self.dataType(named: name, in: own), seen.insert(type.name).inserted else { continue }
      declarations.append(Self.declaration(of: type))
      switch type.kind {
      case .structure(let fields), .union(let fields), .request(let fields):
        queue += fields.flatMap { Self.typeNames(in: $0.type) }
      case .enumeration, .stringValue:
        break
      }
    }
    return declarations
  }

  /// The data type a header writes as `name`: by its qualified name, or by
  /// its last component (a group's functions name their types unqualified).
  static func dataType(named name: String, in types: [DataType]) -> DataType? {
    types.first { $0.name == name } ?? types.first { $0.name.hasSuffix("." + name) }
  }

  /// The type-like words of a Swift type spelling or header.
  static func typeNames(in text: String) -> [String] {
    text.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") })
      .map(String.init)
      .filter { $0.first?.isUppercase == true }
  }

  /// How many of an open string type's known values a declaration lists:
  /// EC2's instance types alone are over a thousand, and any string works.
  static let knownValuesShown = 24

  static func declaration(of type: DataType) -> String {
    let summary = type.description.split(separator: "\n").first.map { "/// \($0)\n" } ?? ""
    switch type.kind {
    case .structure(let fields):
      return summary + "struct \(type.name) {\n"
        + fields.map { "  var \($0.name): \($0.type)" + ($0.defaultValue.map { " = \($0)" } ?? "") }.joined(separator: "\n")
        + "\n}"
    case .request(let fields):
      // Built in any order: `Name()` then one modifier per field to set.
      let example = fields.first.map { ".\($0.name)(…)" } ?? ""
      return summary + "struct \(type.name) {  // \(type.name)()\(example)…: set fields with modifiers, in any order\n"
        + fields.map { "  var \($0.name): \($0.type) = \($0.defaultValue ?? "nil")" }.joined(separator: "\n")
        + "\n}"
    case .union(let fields):
      return summary + "enum \(type.name) {  // exactly one\n"
        + fields.map { "  case \($0.name)(\($0.type)\($0.defaultValue.map { " = \($0)" } ?? ""))" }.joined(separator: "\n")
        + "\n}"
    case .enumeration(let rawType, let cases):
      return summary + "enum \(type.name): \(rawType) {\n"
        + cases.map { "  case \($0.name) = \($0.rawValue)" }.joined(separator: "\n") + "\n}"
    case .stringValue(let cases):
      return summary + "struct \(type.name): RawRepresentable {  // any String; known values:\n"
        + cases.prefix(knownValuesShown).map { "  static let \($0.name) = \($0.rawValue)" }.joined(separator: "\n")
        + (cases.count > knownValuesShown ? "\n  // … and \(cases.count - knownValuesShown) more" : "") + "\n}"
    }
  }
}

extension HSRScriptInterface {
  /// The data types of `group` (nil: the App's module) a module holding
  /// only `functions` needs: the types their headers and requests name, the
  /// types named in `names` (what a script refers to by itself), and the
  /// types their fields name in turn, in declaration order
  /// (PLUGIN_ARCHITECTURE.md, Modules on each computer).
  public func types(in group: String?, for functions: [Function], naming names: Set<String>) -> [DataType] {
    let own = types.filter { $0.group == group }
    var byName: [String: [DataType]] = [:]
    for type in own {
      let parts = type.name.split(separator: ".")
      for index in parts.indices {
        byName[parts[index...].joined(separator: "."), default: []].append(type)
      }
    }
    var queue = functions.flatMap { function in
      Self.typeNames(in: function.header) + Self.typeNames(in: function.request)
        + Self.typeNames(in: function.parameters.map(\.type).joined(separator: " "))
    }
    queue += own.compactMap { type in
      type.name.split(separator: ".").last.map(String.init).flatMap { names.contains($0) ? type.name : nil }
    }
    var needed: Set<String> = []
    while let name = queue.popLast() {
      for type in byName[name] ?? [] where needed.insert(type.name).inserted {
        // A nested type needs the type it is nested in.
        let parent = type.name.split(separator: ".").dropLast().joined(separator: ".")
        if !parent.isEmpty { queue.append(parent) }
        switch type.kind {
        case .structure(let fields), .union(let fields), .request(let fields):
          queue += fields.flatMap { Self.typeNames(in: $0.type) + ($0.defaultValue.map(Self.typeNames(in:)) ?? []) }
        case .enumeration, .stringValue:
          break
        }
      }
    }
    return own.filter { needed.contains($0.name) }
  }
}
