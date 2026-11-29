import Foundation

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
    while !queue.isEmpty, declarations.count < limit {
      let name = queue.removeFirst()
      guard let type = dataType(named: name), seen.insert(type.name).inserted else { continue }
      declarations.append(Self.declaration(of: type))
      switch type.kind {
      case .structure(let fields), .union(let fields):
        queue += fields.flatMap { Self.typeNames(in: $0.type) }
      case .enumeration, .stringValue:
        break
      }
    }
    return declarations
  }

  /// The data type a header writes as `name`: by its qualified name, or by
  /// its last component (a group's functions name their types unqualified).
  func dataType(named name: String) -> DataType? {
    types.first { $0.name == name } ?? types.first { $0.name.hasSuffix("." + name) }
  }

  /// The type-like words of a Swift type spelling or header.
  static func typeNames(in text: String) -> [String] {
    text.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") })
      .map(String.init)
      .filter { $0.first?.isUppercase == true }
  }

  static func declaration(of type: DataType) -> String {
    let summary = type.description.split(separator: "\n").first.map { "/// \($0)\n" } ?? ""
    switch type.kind {
    case .structure(let fields):
      return summary + "struct \(type.name) {\n"
        + fields.map { "  var \($0.name): \($0.type)" + ($0.defaultValue.map { " = \($0)" } ?? "") }.joined(separator: "\n")
        + "\n}"
    case .union(let fields):
      return summary + "enum \(type.name) {  // exactly one\n"
        + fields.map { "  case \($0.name)(\($0.type))" }.joined(separator: "\n") + "\n}"
    case .enumeration(let rawType, let cases):
      return summary + "enum \(type.name): \(rawType) {\n"
        + cases.map { "  case \($0.name) = \($0.rawValue)" }.joined(separator: "\n") + "\n}"
    case .stringValue(let cases):
      return summary + "struct \(type.name): RawRepresentable {  // any String; known values:\n"
        + cases.map { "  static let \($0.name) = \($0.rawValue)" }.joined(separator: "\n") + "\n}"
    }
  }
}
