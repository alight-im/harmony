import Foundation
@testable import HarmonyCore
import Testing

/// The XML form agents read and write (docs/PAGES.md, The XML form).
@Suite("Page XML")
struct PageXMLTests {
  static let page = PageRecord(
    owner: "u", page: "p1", parent: "p0", title: "Launch \"plan\"", icon: "🚀",
    blocks: [
      PageBlock(id: "h", kind: .heading1, text: "Goals"),
      PageBlock(id: "t", kind: .text, text: "Ship **pages** & <u>XML</u> by 5 < 6"),
      PageBlock(id: "g", kind: .toggle, text: "Details", open: false, children: [
        PageBlock(id: "b1", kind: .bulleted, text: "Typed"),
        PageBlock(id: "c", kind: .todo, text: "Done?", checked: true),
      ]),
      PageBlock(id: "d", kind: .divider),
      PageBlock(id: "l", kind: .page, text: "p9"),
    ],
    order: 2, version: 7, created: 1, updated: 99)

  @Test func aPageReadsBackAsTheSameTypedPage() throws {
    let xml = PageXML.document(for: Self.page)
    #expect(xml.hasPrefix("<page id=\"p1\" version=\"7\" title=\"Launch &quot;plan&quot;\" icon=\"🚀\" parent=\"p0\" order=\"2\" updated=\"99\">"))
    #expect(xml.contains("<page-link id=\"l\" page=\"p9\"/>"))
    #expect(xml.contains("<divider id=\"d\"/>"))
    let draft = try PageXML.draft(from: xml)
    #expect(draft.id == "p1")
    #expect(draft.version == 7)
    #expect(draft.title == Self.page.title)
    #expect(draft.parent == "p0")
    #expect(draft.order == 2)
    #expect(draft.blocks == Self.page.blocks)
  }

  @Test func blocksWithoutIDsGetNewOnesAndUnderlineStaysText() throws {
    var next = 0
    let draft = try PageXML.draft(from: """
      <?xml version="1.0"?>
      <page title="New">
        <!-- a comment -->
        <text>Hello <u>there</u> &amp; welcome</text>
        <bulleted>One<numbered>Inner</numbered></bulleted>
        <text><![CDATA[<raw>]]></text>
      </page>
      """, makeID: { next += 1; return "n\(next)" })
    #expect(draft.id == nil && draft.version == nil && draft.order == nil)
    #expect(draft.blocks == [
      PageBlock(id: "n1", kind: .text, text: "Hello <u>there</u> & welcome"),
      PageBlock(id: "n2", kind: .bulleted, text: "One", children: [PageBlock(id: "n3", kind: .numbered, text: "Inner")]),
      PageBlock(id: "n4", kind: .text, text: "<raw>"),
    ])
  }

  @Test(arguments: [
    ("<page title=\"x\"><image id=\"a\"/></page>", "<image> is not a block"),
    ("<page title=\"x\" colour=\"red\"/>", "<page> has no attribute colour"),
    ("<page title=\"x\">loose</page>", "text must be inside a block"),
    ("<page title=\"x\"><text id=\"a\">a</text><text id=\"a\">b</text></page>", "is used more than once"),
    ("<page title=\"x\"><quote id=\"q\"><text>no</text></quote></page>", "cannot hold blocks"),
    ("<page title=\"x\"><text id=\"a\" checked=\"true\">a</text></page>", "has no attribute checked"),
    ("<page title=\"x\"><page-link id=\"l\"/></page>", "needs page="),
    ("<page title=\"x\"><page id=\"l\"/></page>", "only the root"),
    ("<page title=\"  \"/>", "a page needs a title"),
    ("<page><text>a</text></page>", "needs a title"),
    ("<page title=\"x\"><text>a</page>", "closes <text>"),
    ("<page title=\"x\"/><page title=\"y\"/>", "only one root"),
    ("<!DOCTYPE page><page title=\"x\"/>", "DTD"),
    ("<page title=\"x\"><text>a & b</text></page>", "reference"),
    ("<p:page title=\"x\"/>", "namespaces"),
    ("<pages/>", "root element must be <page>"),
    ("<page title=\"x\" version=\"0\"/>", "positive whole number"),
  ])
  func invalidXMLIsRefusedWithWhy(xml: String, reason: String) {
    #expect {
      _ = try PageXML.draft(from: xml)
    } throws: { error in
      "\(error)".contains(reason)
    }
  }

  @Test func errorsSayWhere() {
    #expect {
      _ = try PageXML.draft(from: "<page title=\"x\">\n  <text>a</text>\n  <bogus/>\n</page>")
    } throws: { error in
      (error as? PageXMLError)?.position == XMLPosition(line: 3, column: 3)
    }
  }

  @Test func tooDeepNestingIsRefused() {
    var xml = "<page title=\"x\">"
    for level in 0..<9 { xml += "<bulleted id=\"b\(level)\">" }
    for _ in 0..<9 { xml += "</bulleted>" }
    xml += "</page>"
    #expect { _ = try PageXML.draft(from: xml) } throws: { "\($0)".contains("nest at most 8") }
  }

  @Test func theOutlineListsPagesInTreeOrder() {
    let pages = [
      PageRecord(owner: "u", page: "c", parent: "a", title: "C", order: 2, created: 0, updated: 0),
      PageRecord(owner: "u", page: "b", title: "B", order: 2, created: 0, updated: 0),
      PageRecord(owner: "u", page: "a", title: "A", order: 1, created: 0, updated: 0),
      PageRecord(owner: "u", page: "d", parent: "a", title: "D", order: 1, created: 0, updated: 0),
      PageRecord(owner: "u", page: "o", parent: "gone", title: "Orphan", order: 0.5, created: 0, updated: 0),
    ]
    #expect(PageXML.treeOrder(pages).map(\.page) == ["o", "a", "d", "c", "b"])
    let outline = PageXML.outline(of: pages)
    #expect(outline.hasPrefix("<pages>\n  <page id=\"o\" version=\"1\" title=\"Orphan\" parent=\"gone\" order=\"0.5\" updated=\"0\"/>"))
  }
}
