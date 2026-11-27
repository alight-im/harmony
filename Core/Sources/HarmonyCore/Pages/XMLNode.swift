/// A piece of an XML element's content, as ``XMLReader`` reads it.
enum XMLNode: Sendable, Equatable {
  case element(XMLElement)
  /// Character data, with references and CDATA already resolved.
  case text(String)
}

/// One XML element: its name, attributes in document order, content, and
/// where it starts, for error messages.
struct XMLElement: Sendable, Equatable {
  var name: String
  var attributes: [(name: String, value: String)]
  var content: [XMLNode]
  var position: XMLPosition

  /// The value of attribute `name`, or nil.
  func attribute(_ name: String) -> String? { attributes.first { $0.name == name }?.value }

  static func == (lhs: XMLElement, rhs: XMLElement) -> Bool {
    lhs.name == rhs.name && lhs.content == rhs.content && lhs.position == rhs.position
      && lhs.attributes.elementsEqual(rhs.attributes) { $0.name == $1.name && $0.value == $1.value }
  }
}

/// A line and column in an XML document, both from 1.
public struct XMLPosition: Sendable, Equatable, CustomStringConvertible {
  public var line: Int
  public var column: Int

  public var description: String { "line \(line), column \(column)" }
}
