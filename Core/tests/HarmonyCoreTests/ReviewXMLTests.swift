import Foundation
@testable import HarmonyCore
import Testing

/// The review XML form models answer in (docs/REVIEW.md, The review XML form).
@Suite("Review XML")
struct ReviewXMLTests {
  @Test func theLastReviewInAnAnswerIsRead() throws {
    let text = """
      I looked at the store. An earlier draft: <review verdict="approve"><summary>x</summary></review>

      <review verdict="request-changes">
        <summary>The cache never expires old entries.</summary>
        <finding path="Sources/Store.swift" line="88" severity="blocking">`expiry` is read before it is loaded: `Array&lt;Int&gt;` &amp; more.</finding>
        <finding path="Sources/Store.swift" severity="advice">Split the file.</finding>
        <finding severity="advice">No restart test.</finding>
      </review>
      """
    let answer = try ReviewXML.answer(in: text)
    #expect(answer.verdict == .requestChanges)
    #expect(answer.summary == "The cache never expires old entries.")
    #expect(answer.findings == [
      ReviewFinding(path: "Sources/Store.swift", line: 88, severity: .blocking,
        text: "`expiry` is read before it is loaded: `Array<Int>` & more."),
      ReviewFinding(path: "Sources/Store.swift", severity: .advice, text: "Split the file."),
      ReviewFinding(severity: .advice, text: "No restart test."),
    ])
  }

  @Test func aReviewMentionedInsideTheReviewIsNotTakenForIt() throws {
    let text = """
      <review verdict="approve">
        <summary>Fine.</summary>
        <finding severity="advice">The prompt asks for <review> at the end.</finding>
      </review>
      """
    #expect(throws: ReviewXMLError.self) { try ReviewXML.answer(in: text) }
    let escaped = text.replacingOccurrences(of: "for <review> at", with: "for &lt;review&gt; at")
    #expect(try ReviewXML.answer(in: escaped).findings.count == 1)
    let mentionedAfter = "<review verdict=\"approve\"><summary>Fine.</summary></review>\nAs asked, that was the <review>."
    #expect(try ReviewXML.answer(in: mentionedAfter).verdict == .approve)
  }

  @Test func aWrittenReviewReadsBackTheSame() throws {
    let answer = ReviewAnswer(verdict: .approve, summary: "Fine <ok> & good.", findings: [
      ReviewFinding(path: "a \"b\".swift", line: 3, severity: .advice, text: "Use `Set<String>`."),
    ])
    #expect(try ReviewXML.answer(in: ReviewXML.document(answer)) == answer)
  }

  @Test(arguments: [
    ("no review here", "The answer has no <review> element."),
    ("<review verdict=\"approve\"><summary>s</summary>", "The <review> element is not closed with </review>."),
    ("<review verdict=\"maybe\"><summary>s</summary></review>", "The verdict is \"maybe\": it is approve or request-changes. (line 1, column 1)"),
    ("<review verdict=\"approve\"></review>", "<review> has no <summary>. (line 1, column 1)"),
    ("<review verdict=\"approve\"><summary>s</summary><finding line=\"2\" severity=\"advice\">t</finding></review>",
     "<finding> has a line but no path. (line 1, column 47)"),
    ("<review verdict=\"approve\"><summary>Use <b>x</b></summary></review>",
     "<summary> holds an element <b>: write < as &lt; and & as &amp; in text. (line 1, column 40)"),
  ])
  func unreadableReviewsSayWhy(text: String, reason: String) {
    #expect(throws: ReviewXMLError.self) { try ReviewXML.answer(in: text) }
    do {
      _ = try ReviewXML.answer(in: text)
    } catch {
      #expect(error.description == reason)
    }
  }
}
