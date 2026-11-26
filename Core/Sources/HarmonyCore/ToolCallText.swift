import Kten

/// Tool arguments and results as the person reads them: text as itself,
/// lists one item a line, and objects as `name: value` lines, never the
/// Swift description of a Kten value.
public enum ToolCallText {
  /// The top-level arguments, in `order` first (the schema's), then the rest
  /// by name. A value that is not an object is one field named `input`.
  public static func fields(_ value: KtenValue, order: [String] = []) -> [ToolCallField] {
    guard case .object(let object) = value else {
      if case .null = value { return [] }
      return [ToolCallField(name: "input", value: text(value))]
    }
    let rest = object.keys.filter { !order.contains($0) }.sorted()
    return (order + rest).compactMap { name in
      guard let field = object[name] else { return nil }
      if case .null = field { return nil }
      return ToolCallField(name: name, value: text(field))
    }
  }

  /// `value` as readable text.
  public static func text(_ value: KtenValue) -> String {
    lines(value, depth: 0).joined(separator: "\n")
  }

  private static func lines(_ value: KtenValue, depth: Int) -> [String] {
    let indent = String(repeating: "  ", count: depth)
    switch value {
    case .null: return [indent + "none"]
    case .bool(let flag): return [indent + (flag ? "yes" : "no")]
    case .signed(let number): return [indent + String(number)]
    case .unsigned(let number): return [indent + String(number)]
    case .floating(let number): return [indent + String(number)]
    case .string(let string):
      return string.split(separator: "\n", omittingEmptySubsequences: false).map { indent + $0 }
    case .bytes(let bytes): return [indent + "\(bytes.count) bytes"]
    case .array(let items):
      return items.flatMap { item -> [String] in
        let inner = lines(item, depth: depth + 1)
        guard let first = inner.first else { return [] }
        return [indent + "- " + first.dropFirst(indent.count + 2)] + inner.dropFirst()
      }
    case .object(let object):
      return object.keys.sorted().flatMap { name -> [String] in
        guard let field = object[name] else { return [] }
        switch field {
        case .array, .object:
          return [indent + name + ":"] + lines(field, depth: depth + 1)
        default:
          let inner = lines(field, depth: depth)
          guard let first = inner.first else { return [] }
          return [indent + name + ": " + first.dropFirst(indent.count)] + inner.dropFirst()
        }
      }
    }
  }
}
