#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The XML a page call sends: one whole page (docs/PAGES.md, The XML form).
public struct HSRPageXML: Codable, Sendable {
  public var xml: String
  public init(xml: String) { self.xml = xml }
}

extension HSRPageStore {
  /// Every page as the page list XML: one `<page>` per page, in tree order,
  /// with its id, version, title, icon, parent and order, and no blocks.
  public func outline() throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "pages.outline", request: HSRNoArguments(), as: String.self)
  }

  /// One page, whole, as XML: the root `<page>` with its fields, then one
  /// element per block (`text`, `heading1`…`heading4`, `bulleted`,
  /// `numbered`, `todo checked=`, `toggle open=`, `quote`, `divider`,
  /// `page-link page=`). A block's text is inline Markdown.
  public func read(_ id: String) throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "pages.read", request: HSRPageID(id: id), as: String.self)
  }

  /// Creates a page from its XML, in the form `read` gives, without `id`
  /// or `version`; answers the new page's id.
  public func create(_ xml: String) throws -> String {
    try HSRRemoteCall.call(plugin: "HSR", operation: "pages.create", request: HSRPageXML(xml: xml), as: String.self)
  }

  /// Replaces a page with its XML, in the form `read` gives, with its `id`
  /// and the `version` read, so a change made meanwhile is refused instead
  /// of overwritten; answers the new version.
  public func update(_ xml: String) throws -> Int64 {
    try HSRRemoteCall.call(plugin: "HSR", operation: "pages.update", request: HSRPageXML(xml: xml), as: Int64.self)
  }
}
