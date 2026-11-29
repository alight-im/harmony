import Foundation
/// Any value as indented `name: value` lines for people, built from its
/// stored properties: what `harmony get` prints for records without a
/// one-line summary (`account`, `preferences`). Nil values are left out.
enum ReadableText {
  static func lines(of value: Any, indent: String = "") -> [String] {
    let mirror = Mirror(reflecting: value)
    switch mirror.displayStyle {
    case .optional:
      guard let wrapped = mirror.children.first?.value else { return [] }
      return lines(of: wrapped, indent: indent)
    case .collection, .set:
      return mirror.children.enumerated().flatMap { index, child in
        nested("\(indent)- [\(index)]", child.value, indent: indent + "  ")
      }
    case .dictionary:
      return mirror.children.flatMap { child in lines(of: child.value, indent: indent) }
    case .struct, .class, .tuple:
      return mirror.children.flatMap { child in
        nested("\(indent)\(child.label ?? "-")", child.value, indent: indent + "  ")
      }
    default:
      return ["\(indent)\(scalar(value))"]
    }
  }

  /// `label: value` on one line for a scalar, else `label:` and the
  /// value's lines below it.
  private static func nested(_ label: String, _ value: Any, indent: String) -> [String] {
    let mirror = Mirror(reflecting: value)
    switch mirror.displayStyle {
    case .optional:
      guard let wrapped = mirror.children.first?.value else { return [] }
      return nested(label, wrapped, indent: indent)
    case .struct, .class, .tuple, .collection, .set, .dictionary:
      let inner = lines(of: value, indent: indent)
      return inner.isEmpty ? [] : ["\(label):"] + inner
    default:
      return ["\(label): \(scalar(value))"]
    }
  }

  private static func scalar(_ value: Any) -> String {
    if let raw = value as? any RawRepresentable { return "\(raw.rawValue)" }
    return "\(value)"
  }
}
