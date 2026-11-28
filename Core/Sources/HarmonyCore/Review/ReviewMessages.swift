import Foundation

/// The first messages and titles of review sessions, from
/// `Resources/ReviewPrompts.md` (docs/REVIEW.md, The pipeline).
public struct ReviewMessages: Sendable {
  /// The most patch text a session's first message holds; files past it are
  /// listed and the reviewer reads them in the Work folder.
  public static let patchBudget = 300_000

  private let library: AgentPromptLibrary

  /// Loads the bundled review prompts.
  public init() throws {
    library = try AgentPromptLibrary.loadReviewPrompts()
  }

  /// The first message of reviewer `number` of `count`.
  public func reviewer(_ snapshot: ChangeSnapshot, number: Int, count: Int) throws -> String {
    try library.render(section: "review.reviewer", values: [
      "number": "\(number)", "count": "\(count)", "change": try change(snapshot),
    ])
  }

  /// The final review's first message: the change and every reviewer's report.
  public func judge(_ snapshot: ChangeSnapshot, reports: [ReviewerReport]) throws -> String {
    var sections: [String] = []
    for report in reports {
      let heading = "### Review \(report.session.number) (\(report.session.model.provider)/\(report.session.model.model))"
      if let answer = report.answer {
        sections.append("\(heading)\n\n```xml\n\(ReviewXML.document(answer))\n```")
      } else {
        sections.append("\(heading)\n\nNo review: \(report.missing ?? "unknown").")
      }
    }
    return try library.render(section: "review.judge", values: [
      "count": "\(reports.count)", "change": try change(snapshot),
      "reviews": "### The reviews\n\n" + sections.joined(separator: "\n\n"),
    ])
  }

  /// What the final review is sent when its answer could not be read.
  public func judgeAgain(_ error: ReviewXMLError) throws -> String {
    try library.render(section: "review.judge-again", values: ["error": error.description])
  }

  /// A reviewer session's title: `Review 2/3: <title> (<model>)`.
  public static func reviewerTitle(_ title: String, number: Int, count: Int, model: ModelRoute) -> String {
    clipped("Review \(number)/\(count): \(title) (\(model.model))")
  }

  /// The final review session's title.
  public static func judgeTitle(_ title: String) -> String {
    clipped("Final review: \(title)")
  }

  private static func clipped(_ title: String) -> String {
    title.count <= 200 ? title : String(title.prefix(199)) + "…"
  }

  /// The change as every session reads it: header, description, files and
  /// as many patches as fit ``patchBudget``.
  private func change(_ snapshot: ChangeSnapshot) throws -> String {
    var header = [
      "- **\(snapshot.title)**",
      "- \(snapshot.reference.label), revision \(snapshot.revision), on \(snapshot.base)",
      "- by \(snapshot.author)",
    ]
    if let url = snapshot.url { header.append("- \(url)") }
    var files: [String] = []
    var patches: [String] = []
    var left = Self.patchBudget
    for file in snapshot.files {
      let moved = file.previousPath.map { " (from \($0))" } ?? ""
      files.append("- `\(file.path)`: \(file.status.rawValue)\(moved)")
      guard let patch = file.patch else {
        patches.append("##### \(file.path)\n\nBinary file; not shown.")
        continue
      }
      guard patch.count <= left else {
        patches.append("##### \(file.path)\n\nIts patch does not fit here: read the file in the Work folder.")
        continue
      }
      left -= patch.count
      patches.append("##### \(file.path)\n\n```diff\n\(patch)\n```")
    }
    let description = snapshot.description.trimmingCharacters(in: .whitespacesAndNewlines)
    return try library.render(section: "review.change", values: [
      "header": header.joined(separator: "\n"),
      "description": description.isEmpty ? "(none)" : description,
      "files": files.joined(separator: "\n"),
      "patches": "#### Patches\n\n" + patches.joined(separator: "\n\n"),
    ])
  }
}
