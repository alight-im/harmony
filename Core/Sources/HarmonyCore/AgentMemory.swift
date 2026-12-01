/// What Harmony remembers about the person, as the `agent.memory` and
/// `agent.memory-update` prompt sections show it.
public struct AgentMemory: Sendable, Equatable {
  /// The profile document, as Markdown; empty when there is none yet.
  public var profile: String
  /// The index of memory pages, one `- [[id]] title: summary` line each;
  /// empty when there are none.
  public var pages: String

  public init(profile: String, pages: String) {
    self.profile = profile
    self.pages = pages
  }

  /// Whether there is neither a profile nor a page.
  public var isEmpty: Bool { profile.isEmpty && pages.isEmpty }

  /// The index line of one page.
  public static func indexLine(id: String, title: String, summary: String) -> String {
    "- [[\(id)]] \(title)" + (summary.isEmpty ? "" : ": \(summary)")
  }

  /// The prompt values of this memory: `profile` and `pages`, with a word for
  /// each that is empty.
  var promptValues: [String: String] {
    ["profile": profile.isEmpty ? "(nothing yet)" : profile, "pages": pages.isEmpty ? "(none yet)" : pages]
  }
}
