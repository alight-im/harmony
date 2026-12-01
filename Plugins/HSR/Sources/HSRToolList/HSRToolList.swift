import Foundation

/// The tool list: every script API function, generated at build time from
/// the script SDK (PLUGIN_ARCHITECTURE.md, Tool discovery), and the plugins
/// they belong to.
public enum HSRToolList {
  /// Every tool, sorted by name.
  public static var all: [HSRTool] { generated }

  /// The name of every tool, as a script calls it: what the Work prompt
  /// lists.
  public static var names: [String] { generated.map(\.name) }

  /// The tool a script calls by `name`, if there is one.
  public static func tool(named name: String) -> HSRTool? {
    generated.first { $0.name == name }
  }

  /// The tools whose name or description contains `query`, ignoring case.
  public static func search(_ query: String) -> [HSRTool] {
    let words = query.lowercased().split(separator: " ").map(String.init)
    guard !words.isEmpty else { return [] }
    return generated.filter { tool in
      let text = (tool.name + " " + tool.description).lowercased()
      return words.allSatisfy(text.contains)
    }
  }

  /// The plugins, from their Markdown files (`Skills/<plugin>.md`: the
  /// first paragraph is the summary, the rest the skill).
  ///
  /// - Throws: When a plugin's file cannot be read.
  public static func plugins() throws -> [HSRPlugin] {
    let names = Array(Set(generated.map(\.plugin))).sorted()
    return try names.map { name in
      guard let url = Bundle.module.url(forResource: name, withExtension: "md") else {
        throw HSRToolListError.missingSkill(name)
      }
      let text = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
      let parts = text.components(separatedBy: "\n\n")
      return HSRPlugin(
        name: name, summary: parts.first ?? "",
        skill: parts.dropFirst().joined(separator: "\n\n"))
    }
  }
}

/// Why the tool list's plugin text could not be read.
public enum HSRToolListError: Error, Sendable, LocalizedError {
  case missingSkill(String)

  public var errorDescription: String? {
    switch self {
    case .missingSkill(let plugin): "The HSR plugin \(plugin) has no Skills/\(plugin).md."
    }
  }
}
