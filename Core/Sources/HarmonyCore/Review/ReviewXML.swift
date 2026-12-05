import AlightPaperKit
import Foundation

/// Reads and writes the review XML form (docs/REVIEW.md, The review XML
/// form) with the page XML reader's rules (docs/PAGES.md, The XML form).
public enum ReviewXML {
  /// Reads the last `<review verdict=…>` … `</review>` element in a model's
  /// answer.
  ///
  /// - Throws: ``ReviewXMLError`` saying what is wrong and where.
  public static func answer(in text: String) throws(ReviewXMLError) -> ReviewAnswer {
    // The element itself carries a verdict; a `<review>` a model mentions
    // in its prose or inside a finding does not, so it is never taken for it.
    guard let start = text.range(of: "<review verdict=", options: .backwards)
      ?? text.range(of: "<review", options: .backwards)
    else {
      throw ReviewXMLError("The answer has no <review> element.")
    }
    guard let end = text.range(of: "</review>", range: start.upperBound..<text.endIndex) else {
      throw ReviewXMLError("The <review> element is not closed with </review>.")
    }
    let document = String(text[start.lowerBound..<end.upperBound])
    let root: PaperXMLElement
    do { root = try PaperXMLReader.root(of: document) } catch {
      throw ReviewXMLError(error.reason, at: error.position)
    }
    return try answer(from: root)
  }

  /// Writes `answer` in the review XML form, as reviewers' reviews are shown
  /// to the final review.
  public static func document(_ answer: ReviewAnswer) -> String {
    var lines = ["<review verdict=\"\(answer.verdict.xmlName)\">", "  <summary>\(escaped(answer.summary))</summary>"]
    for finding in answer.findings {
      var attributes = ""
      if let path = finding.path { attributes += " path=\"\(escaped(path, attribute: true))\"" }
      if let line = finding.line { attributes += " line=\"\(line)\"" }
      attributes += " severity=\"\(finding.severity.rawValue)\""
      lines.append("  <finding\(attributes)>\(escaped(finding.text))</finding>")
    }
    lines.append("</review>")
    return lines.joined(separator: "\n")
  }

  private static func answer(from root: PaperXMLElement) throws(ReviewXMLError) -> ReviewAnswer {
    guard root.name == "review" else { throw ReviewXMLError("The root element is <\(root.name)>, not <review>.") }
    try onlyAttributes(["verdict"], of: root)
    guard let verdictName = root.attribute("verdict") else {
      throw ReviewXMLError("<review> has no verdict.", at: root.position)
    }
    guard let verdict = ReviewVerdict(xmlName: verdictName) else {
      throw ReviewXMLError("The verdict is \"\(verdictName)\": it is approve or request-changes.", at: root.position)
    }
    var summary: String?
    var findings: [ReviewFinding] = []
    for node in root.content {
      switch node {
      case .text(let text):
        guard text.allSatisfy(\.isWhitespace) else {
          throw ReviewXMLError("Text outside <summary> and <finding>: \(text.prefix(60))", at: root.position)
        }
      case .element(let element):
        switch element.name {
        case "summary":
          try onlyAttributes([], of: element)
          guard summary == nil else { throw ReviewXMLError("<review> has a second <summary>.", at: element.position) }
          summary = try plainText(of: element)
        case "finding":
          findings.append(try finding(from: element))
        default:
          throw ReviewXMLError("Unknown element <\(element.name)>.", at: element.position)
        }
      }
    }
    guard let summary, !summary.isEmpty else { throw ReviewXMLError("<review> has no <summary>.", at: root.position) }
    return ReviewAnswer(verdict: verdict, summary: summary, findings: findings)
  }

  private static func finding(from element: PaperXMLElement) throws(ReviewXMLError) -> ReviewFinding {
    try onlyAttributes(["path", "line", "severity"], of: element)
    guard let severityName = element.attribute("severity") else {
      throw ReviewXMLError("<finding> has no severity.", at: element.position)
    }
    guard let severity = ReviewFinding.Severity(rawValue: severityName) else {
      throw ReviewXMLError(
        "The severity is \"\(severityName)\": it is blocking or advice.", at: element.position)
    }
    let path = element.attribute("path").flatMap { $0.isEmpty ? nil : $0 }
    var line: Int?
    if let lineText = element.attribute("line") {
      guard let number = Int(lineText), number > 0 else {
        throw ReviewXMLError("The line is \"\(lineText)\": it is a positive whole number.", at: element.position)
      }
      guard path != nil else { throw ReviewXMLError("<finding> has a line but no path.", at: element.position) }
      line = number
    }
    let text = try plainText(of: element)
    guard !text.isEmpty else { throw ReviewXMLError("<finding> has no text.", at: element.position) }
    return ReviewFinding(path: path, line: line, severity: severity, text: text)
  }

  private static func plainText(of element: PaperXMLElement) throws(ReviewXMLError) -> String {
    var text = ""
    for node in element.content {
      switch node {
      case .text(let piece): text += piece
      case .element(let inner):
        throw ReviewXMLError(
          "<\(element.name)> holds an element <\(inner.name)>: write < as &lt; and & as &amp; in text.",
          at: inner.position)
      }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func onlyAttributes(_ allowed: Set<String>, of element: PaperXMLElement) throws(ReviewXMLError) {
    if let unknown = element.attributes.first(where: { !allowed.contains($0.name) }) {
      throw ReviewXMLError("Unknown attribute \(unknown.name) on <\(element.name)>.", at: element.position)
    }
  }

  private static func escaped(_ text: String, attribute: Bool = false) -> String {
    var result = text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    if attribute { result = result.replacingOccurrences(of: "\"", with: "&quot;") }
    return result
  }
}
