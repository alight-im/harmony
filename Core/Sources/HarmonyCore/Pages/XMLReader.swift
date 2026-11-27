/// Reads the small XML subset the page form uses (docs/PAGES.md, The XML
/// form): elements, attributes, character data, the five predefined entity
/// references, numeric character references, CDATA sections and comments,
/// after an optional `<?xml …?>` declaration.
///
/// It refuses DTDs, other processing instructions, namespaces (a `:` in a
/// name), malformed markup and more than ``maximumDepth`` nested elements.
/// It is written by hand rather than on Foundation's `XMLParser`, which is
/// missing from some of the platforms Harmony must reach.
struct XMLReader {
  /// The deepest nesting of elements read.
  static let maximumDepth = 64

  private let scalars: [Unicode.Scalar]
  private var index = 0
  private var line = 1
  private var column = 1

  /// Reads `document` and answers its root element.
  ///
  /// - Throws: ``PageXMLError`` with the position of the first problem.
  static func root(of document: String) throws(PageXMLError) -> XMLElement {
    var reader = XMLReader(scalars: Array(document.unicodeScalars))
    return try reader.readDocument()
  }

  private init(scalars: [Unicode.Scalar]) { self.scalars = scalars }

  private var position: XMLPosition { XMLPosition(line: line, column: column) }
  private var atEnd: Bool { index >= scalars.count }

  private mutating func readDocument() throws(PageXMLError) -> XMLElement {
    if !atEnd, scalars[index] == "\u{FEFF}" { advance() }
    if starts(with: "<?xml") {
      let start = position
      guard skip(through: "?>") else { throw PageXMLError("the XML declaration does not end", at: start) }
    }
    try skipMisc()
    guard !atEnd else { throw PageXMLError("the document is empty", at: position) }
    guard starts(with: "<"), !starts(with: "</") else {
      throw PageXMLError("expected the root element", at: position)
    }
    let root = try readElement(depth: 1)
    try skipMisc()
    guard atEnd else { throw PageXMLError("only one root element is allowed", at: position) }
    return root
  }

  /// Skips whitespace and comments between top-level markup.
  private mutating func skipMisc() throws(PageXMLError) {
    while !atEnd {
      if isWhitespace(scalars[index]) {
        advance()
      } else if starts(with: "<!--") {
        try skipComment()
      } else if starts(with: "<!DOCTYPE") || starts(with: "<!doctype") {
        throw PageXMLError("a DTD is not allowed", at: position)
      } else if starts(with: "<?") {
        throw PageXMLError("processing instructions are not allowed", at: position)
      } else {
        return
      }
    }
  }

  private mutating func skipComment() throws(PageXMLError) {
    let start = position
    advance(by: 4)
    guard skip(through: "-->") else { throw PageXMLError("a comment does not end", at: start) }
  }

  private mutating func readElement(depth: Int) throws(PageXMLError) -> XMLElement {
    let start = position
    guard depth <= Self.maximumDepth else {
      throw PageXMLError("elements nest more than \(Self.maximumDepth) deep", at: start)
    }
    advance()  // <
    let name = try readName()
    var attributes: [(name: String, value: String)] = []
    while true {
      let hadSpace = skipWhitespace()
      guard !atEnd else { throw PageXMLError("<\(name)> does not end", at: start) }
      if starts(with: "/>") {
        advance(by: 2)
        return XMLElement(name: name, attributes: attributes, content: [], position: start)
      }
      if scalars[index] == ">" {
        advance()
        break
      }
      guard hadSpace else { throw PageXMLError("expected a space before an attribute", at: position) }
      let attributeStart = position
      let attribute = try readName()
      guard !attributes.contains(where: { $0.name == attribute }) else {
        throw PageXMLError("attribute \(attribute) is given twice", at: attributeStart)
      }
      skipWhitespace()
      guard !atEnd, scalars[index] == "=" else { throw PageXMLError("expected = after \(attribute)", at: position) }
      advance()
      skipWhitespace()
      attributes.append((attribute, try readAttributeValue()))
    }
    let content = try readContent(of: name, depth: depth)
    return XMLElement(name: name, attributes: attributes, content: content, position: start)
  }

  private mutating func readContent(of name: String, depth: Int) throws(PageXMLError) -> [XMLNode] {
    var content: [XMLNode] = []
    var text = ""
    func flush() {
      if !text.isEmpty { content.append(.text(text)) }
      text = ""
    }
    while true {
      guard !atEnd else { throw PageXMLError("<\(name)> is not closed") }
      let scalar = scalars[index]
      if scalar == "<" {
        if starts(with: "</") {
          let closeStart = position
          advance(by: 2)
          let closing = try readName()
          skipWhitespace()
          guard !atEnd, scalars[index] == ">" else { throw PageXMLError("expected > to close </\(closing)", at: position) }
          advance()
          guard closing == name else {
            throw PageXMLError("</\(closing)> closes <\(name)>", at: closeStart)
          }
          flush()
          return content
        } else if starts(with: "<!--") {
          try skipComment()
        } else if starts(with: "<![CDATA[") {
          let start = position
          advance(by: 9)
          guard let cdata = read(until: "]]>") else { throw PageXMLError("a CDATA section does not end", at: start) }
          text += cdata
        } else if starts(with: "<?") || starts(with: "<!") {
          throw PageXMLError("only elements, text and comments are allowed here", at: position)
        } else {
          flush()
          content.append(.element(try readElement(depth: depth + 1)))
        }
      } else if scalar == "&" {
        text.unicodeScalars.append(try readReference())
      } else {
        if starts(with: "]]>") { throw PageXMLError("]]> is not allowed in text", at: position) }
        text.unicodeScalars.append(scalar)
        advance()
      }
    }
  }

  private mutating func readName() throws(PageXMLError) -> String {
    let start = position
    var name = ""
    while !atEnd, isNameScalar(scalars[index], first: name.isEmpty) {
      name.unicodeScalars.append(scalars[index])
      advance()
    }
    guard !name.isEmpty else { throw PageXMLError("expected a name", at: start) }
    if !atEnd, scalars[index] == ":" { throw PageXMLError("namespaces are not allowed", at: position) }
    return name
  }

  private mutating func readAttributeValue() throws(PageXMLError) -> String {
    guard !atEnd, scalars[index] == "\"" || scalars[index] == "'" else {
      throw PageXMLError("expected a quoted attribute value", at: position)
    }
    let start = position
    let quote = scalars[index]
    advance()
    var value = ""
    while true {
      guard !atEnd else { throw PageXMLError("an attribute value does not end", at: start) }
      let scalar = scalars[index]
      if scalar == quote {
        advance()
        return value
      }
      if scalar == "<" { throw PageXMLError("< is not allowed in an attribute value", at: position) }
      if scalar == "&" {
        value.unicodeScalars.append(try readReference())
      } else {
        value.unicodeScalars.append(scalar)
        advance()
      }
    }
  }

  /// Reads `&name;`, `&#N;` or `&#xN;` at the reader's position.
  private mutating func readReference() throws(PageXMLError) -> Unicode.Scalar {
    let start = position
    advance()  // &
    var body = ""
    while !atEnd, scalars[index] != ";", body.unicodeScalars.count < 12 {
      body.unicodeScalars.append(scalars[index])
      advance()
    }
    guard !atEnd, scalars[index] == ";" else {
      throw PageXMLError("& must start a reference such as &amp;", at: start)
    }
    advance()
    switch body {
    case "lt": return "<"
    case "gt": return ">"
    case "amp": return "&"
    case "quot": return "\""
    case "apos": return "'"
    default: break
    }
    var number: UInt32?
    if body.hasPrefix("#x") || body.hasPrefix("#X") {
      number = UInt32(body.dropFirst(2), radix: 16)
    } else if body.hasPrefix("#") {
      number = UInt32(body.dropFirst(), radix: 10)
    }
    guard let number, let scalar = Unicode.Scalar(number), number != 0 else {
      throw PageXMLError("&\(body); is not a reference this form knows", at: start)
    }
    return scalar
  }

  /// Reads up to `terminator`, consumes it, and answers what came before; nil
  /// when the document ends first.
  private mutating func read(until terminator: String) -> String? {
    var value = ""
    while !atEnd {
      if starts(with: terminator) {
        advance(by: terminator.unicodeScalars.count)
        return value
      }
      value.unicodeScalars.append(scalars[index])
      advance()
    }
    return nil
  }

  private mutating func skip(through terminator: String) -> Bool { read(until: terminator) != nil }

  @discardableResult
  private mutating func skipWhitespace() -> Bool {
    var skipped = false
    while !atEnd, isWhitespace(scalars[index]) {
      advance()
      skipped = true
    }
    return skipped
  }

  private func starts(with prefix: String) -> Bool {
    var position = index
    for scalar in prefix.unicodeScalars {
      guard position < scalars.count, scalars[position] == scalar else { return false }
      position += 1
    }
    return true
  }

  private mutating func advance(by count: Int = 1) {
    for _ in 0..<count where !atEnd {
      if scalars[index] == "\n" {
        line += 1
        column = 1
      } else {
        column += 1
      }
      index += 1
    }
  }

  private func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
    scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r"
  }

  private func isNameScalar(_ scalar: Unicode.Scalar, first: Bool) -> Bool {
    if scalar == "_" || ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) { return true }
    if first { return scalar.value > 0x7F && scalar.properties.isAlphabetic }
    return scalar == "-" || scalar == "." || ("0"..."9").contains(scalar)
      || (scalar.value > 0x7F && scalar.properties.isAlphabetic)
  }
}
