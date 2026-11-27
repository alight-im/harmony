import Foundation

/// Converts pages between their typed form and the XML form agents read and
/// write (docs/PAGES.md, The XML form).
public enum PageXML {
  /// The largest page XML read, in UTF-8 bytes.
  public static let maximumDocumentBytes = 4 * 1024 * 1024

  /// The attributes the root `page` element may carry.
  static let pageAttributes: Set<String> = [
    "id", "version", "title", "icon", "parent", "order", "section", "project", "updated",
  ]

  // MARK: Typed to XML

  /// One page, whole, as agents read it.
  public static func document(for page: PageRecord) -> String {
    var output = "<page" + attributes(of: page) + ">\n"
    for block in page.blocks { write(block, indent: 1, into: &output) }
    output += "</page>\n"
    return output
  }

  /// Every page, without blocks, in tree order: each page followed by its
  /// children, siblings by `order` (docs/PAGES.md, The XML form).
  public static func outline(of pages: [PageRecord]) -> String {
    var output = "<pages>\n"
    for page in treeOrder(pages) {
      output += "  <page" + attributes(of: page) + "/>\n"
    }
    output += "</pages>\n"
    return output
  }

  /// `pages` in tree order. A page whose parent is missing is at the top;
  /// pages caught in a parent cycle come last, by `order`.
  public static func treeOrder(_ pages: [PageRecord]) -> [PageRecord] {
    let ids = Set(pages.map(\.page))
    let sorted = pages.sorted { ($0.order, $0.page) < ($1.order, $1.page) }
    var children: [String: [PageRecord]] = [:]
    var roots: [PageRecord] = []
    for page in sorted {
      if let parent = page.parent, ids.contains(parent), parent != page.page {
        children[parent, default: []].append(page)
      } else {
        roots.append(page)
      }
    }
    var ordered: [PageRecord] = []
    var visited = Set<String>()
    var stack = Array(roots.reversed())
    while let page = stack.popLast() {
      guard visited.insert(page.page).inserted else { continue }
      ordered.append(page)
      stack += (children[page.page] ?? []).reversed()
    }
    ordered += sorted.filter { !visited.contains($0.page) }
    return ordered
  }

  private static func attributes(of page: PageRecord) -> String {
    var pairs: [(String, String)] = [("id", page.page), ("version", String(page.version)), ("title", page.title)]
    if let icon = page.icon { pairs.append(("icon", icon)) }
    if let parent = page.parent { pairs.append(("parent", parent)) }
    pairs.append(("order", number(page.order)))
    if let section = page.section { pairs.append(("section", section)) }
    if let project = page.project { pairs.append(("project", project)) }
    pairs.append(("updated", String(page.updated)))
    return pairs.map { " \($0.0)=\"\(escapeAttribute($0.1))\"" }.joined()
  }

  private static func write(_ block: PageBlock, indent: Int, into output: inout String) {
    let pad = String(repeating: "  ", count: indent)
    var open = "<\(block.kind.elementName) id=\"\(escapeAttribute(block.id))\""
    if block.kind == .page { open += " page=\"\(escapeAttribute(block.text))\"" }
    if let checked = block.checked { open += " checked=\"\(checked)\"" }
    if let isOpen = block.open { open += " open=\"\(isOpen)\"" }
    let text = block.kind == .page ? "" : escapeText(block.text)
    let children = block.children ?? []
    if text.isEmpty, children.isEmpty {
      output += pad + open + "/>\n"
    } else if children.isEmpty {
      output += pad + open + ">" + text + "</\(block.kind.elementName)>\n"
    } else {
      output += pad + open + ">" + text + "\n"
      for child in children { write(child, indent: indent + 1, into: &output) }
      output += pad + "</\(block.kind.elementName)>\n"
    }
  }

  /// A number as the XML writes it: whole numbers without a fraction.
  static func number(_ value: Double) -> String {
    if value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
    return String(value)
  }

  static func escapeText(_ text: String) -> String {
    var escaped = ""
    escaped.reserveCapacity(text.utf8.count)
    for character in text {
      switch character {
      case "&": escaped += "&amp;"
      case "<": escaped += "&lt;"
      case ">": escaped += "&gt;"
      default: escaped.append(character)
      }
    }
    return escaped
  }

  static func escapeAttribute(_ text: String) -> String {
    escapeText(text).replacingOccurrences(of: "\"", with: "&quot;")
  }

  // MARK: XML to typed

  /// Reads one page's XML and checks it against every page rule.
  ///
  /// - Parameter makeID: makes an id for a block the XML gave none.
  /// - Throws: ``PageXMLError`` for XML that is malformed, does not follow
  ///   the page form, or breaks a page rule.
  public static func draft(
    from document: String, makeID: () -> String = { UUID().uuidString.lowercased() }
  ) throws(PageXMLError) -> PageDraft {
    guard document.utf8.count <= maximumDocumentBytes else {
      throw PageXMLError("the page XML is larger than \(maximumDocumentBytes / (1024 * 1024)) MiB")
    }
    let root = try XMLReader.root(of: document)
    guard root.name == "page" else { throw PageXMLError("the root element must be <page>, not <\(root.name)>", at: root.position) }
    for attribute in root.attributes where !pageAttributes.contains(attribute.name) {
      throw PageXMLError("<page> has no attribute \(attribute.name)", at: root.position)
    }
    guard let title = root.attribute("title") else { throw PageXMLError("<page> needs a title", at: root.position) }
    var draft = PageDraft(
      id: nonEmpty(root.attribute("id")), title: title, icon: nonEmpty(root.attribute("icon")),
      parent: nonEmpty(root.attribute("parent")), section: nonEmpty(root.attribute("section")),
      project: nonEmpty(root.attribute("project")))
    if let version = root.attribute("version") {
      guard let value = Int64(version), value > 0 else {
        throw PageXMLError("version must be a positive whole number", at: root.position)
      }
      draft.version = value
    }
    if let order = root.attribute("order") {
      guard let value = Double(order), value.isFinite else { throw PageXMLError("order must be a number", at: root.position) }
      draft.order = value
    }
    if let updated = root.attribute("updated"), Int64(updated) == nil {
      throw PageXMLError("updated must be a whole number", at: root.position)
    }
    for node in root.content {
      switch node {
      case .text(let text):
        guard text.allSatisfy(\.isWhitespace) else {
          throw PageXMLError("text must be inside a block, such as <text>", at: root.position)
        }
      case .element(let element):
        draft.blocks.append(try block(from: element, makeID: makeID))
      }
    }
    do {
      try PageRules.check(title: draft.title, blocks: draft.blocks)
    } catch {
      throw PageXMLError(error.description)
    }
    return draft
  }

  private static func block(from element: XMLElement, makeID: () -> String) throws(PageXMLError) -> PageBlock {
    guard let kind = PageBlockKind(elementName: element.name) else {
      if element.name == "page" {
        throw PageXMLError("<page> is only the root; a link to a page is <page-link page=\"…\"/>", at: element.position)
      }
      throw PageXMLError("<\(element.name)> is not a block", at: element.position)
    }
    var allowed: Set<String> = ["id"]
    if kind == .todo { allowed.insert("checked") }
    if kind == .toggle { allowed.insert("open") }
    if kind == .page { allowed.insert("page") }
    for attribute in element.attributes where !allowed.contains(attribute.name) {
      throw PageXMLError("<\(element.name)> has no attribute \(attribute.name)", at: element.position)
    }
    var block = PageBlock(id: nonEmpty(element.attribute("id")) ?? makeID(), kind: kind)
    if let checked = element.attribute("checked") { block.checked = try bool(checked, element) }
    if let open = element.attribute("open") { block.open = try bool(open, element) }
    var text = ""
    var children: [PageBlock] = []
    for node in element.content {
      switch node {
      case .text(let piece):
        text += piece
      case .element(let child) where child.name == "u":
        text += "<u>" + (try inlineText(of: child)) + "</u>"
      case .element(let child):
        guard kind.holdsChildren else {
          throw PageXMLError("<\(element.name)> cannot hold blocks such as <\(child.name)>", at: child.position)
        }
        children.append(try self.block(from: child, makeID: makeID))
      }
    }
    text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if kind == .page {
      guard text.isEmpty else { throw PageXMLError("<page-link> has no text", at: element.position) }
      guard let target = nonEmpty(element.attribute("page")) else {
        throw PageXMLError("<page-link> needs page=\"…\" naming the linked page", at: element.position)
      }
      block.text = target
    } else {
      block.text = text
    }
    if !children.isEmpty { block.children = children }
    return block
  }

  /// The text inside an inline `<u>` element, which may hold only text.
  private static func inlineText(of element: XMLElement) throws(PageXMLError) -> String {
    guard element.attributes.isEmpty else { throw PageXMLError("<u> has no attributes", at: element.position) }
    var text = ""
    for node in element.content {
      guard case .text(let piece) = node else { throw PageXMLError("<u> holds only text", at: element.position) }
      text += piece
    }
    return text
  }

  private static func bool(_ value: String, _ element: XMLElement) throws(PageXMLError) -> Bool {
    switch value {
    case "true": return true
    case "false": return false
    default: throw PageXMLError("\(value) is not true or false", at: element.position)
    }
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let value, !value.isEmpty else { return nil }
    return value
  }
}
