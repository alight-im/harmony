/// What a page block is (docs/PAGES.md, The typed form).
///
/// Stored as its raw value; the XML form names each block's element after it,
/// except ``page``, whose element is `page-link`.
public enum PageBlockKind: String, Codable, Sendable, CaseIterable {
  /// A paragraph.
  case text
  case heading1
  case heading2
  case heading3
  case heading4
  /// A bullet item.
  case bulleted
  /// A numbered item; consecutive ones count up.
  case numbered
  /// A checkbox item.
  case todo
  /// A disclosure item whose children show when it is open.
  case toggle
  /// Text with a bar at the leading edge.
  case quote
  /// A hairline; it has no text.
  case divider
  /// A link to another page; the block's text is that page's id.
  case page

  /// Whether blocks of this kind may hold child blocks.
  public var holdsChildren: Bool {
    switch self {
    case .bulleted, .numbered, .todo, .toggle: true
    default: false
    }
  }

  /// The element that stands for this kind in the XML form.
  public var elementName: String { self == .page ? "page-link" : rawValue }

  /// The kind an XML element stands for, or nil for an element that is not a block.
  public init?(elementName: String) {
    if elementName == "page-link" { self = .page; return }
    guard elementName != Self.page.rawValue, let kind = Self(rawValue: elementName) else { return nil }
    self = kind
  }
}
