/// A skill a script launched with `HSR.skills.launch`: its whole `SKILL.md`,
/// which travels beside the script's output because output is cut
/// (docs/DATA.md, Folder instructions).
public struct LaunchedSkill: Codable, Sendable, Equatable {
  /// The most bytes the skills of one call hold together. A skill past it is
  /// refused, never cut.
  public static let bytesLimit = 512 * 1_024

  public var name: String
  /// Where its `SKILL.md` is, relative to the Work folder.
  public var path: String
  public var text: String

  public init(name: String, path: String, text: String) {
    self.name = name
    self.path = path
    self.text = text
  }

  /// `output` followed by the whole text of each of `skills`.
  public static func answer(_ output: String, launching skills: [LaunchedSkill]) -> String {
    ([output] + skills.map { "The skill \($0.name) (\($0.path)), whole:\n\n\($0.text)" })
      .filter { !$0.isEmpty }.joined(separator: "\n\n")
  }
}
