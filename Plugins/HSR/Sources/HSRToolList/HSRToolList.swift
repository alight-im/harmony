#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The base runtime's tool list: every function of the script SDK
/// (`HSR.…`, `StringReplace`, `StringReplaceBatch`), generated at build
/// time from its sources (PLUGIN_ARCHITECTURE.md, Tool discovery). Apps'
/// functions are not here: they come from each App's script interface.
public enum HSRToolList {
  /// Every tool, sorted by name.
  public static var all: [HSRTool] { everything }

  private static let everything: [HSRTool] = generated.sorted { $0.name < $1.name }
  private static let byName: [String: HSRTool] = Dictionary(everything.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

  /// The name of every tool, as a script calls it: what the Work prompt
  /// lists.
  public static var names: [String] { everything.map(\.name) }

  /// The tool a script calls by `name`, if there is one.
  public static func tool(named name: String) -> HSRTool? {
    byName[name]
  }

  /// The tools whose name or description contains `query`, ignoring case.
  public static func search(_ query: String) -> [HSRTool] {
    let words = query.lowercased().split(separator: " ").map(String.init)
    guard !words.isEmpty else { return [] }
    return everything.filter { tool in
      let text = (tool.name + " " + tool.description).lowercased()
      // `contains` would be full Foundation's here, which an App's module does
      // not link.
      return words.allSatisfy { text.firstRange(of: $0) != nil }
    }
  }

  // For the programs that answer with the skill. A Wasm module carries no
  // resource bundle, and reading one is full Foundation's.
  #if !os(WASI)
  /// The base runtime's plugin, from `Skills/HSR.md`: the first paragraph
  /// is the summary, the rest the skill.
  ///
  /// - Throws: When its file cannot be read.
  public static func plugins() throws -> [HSRPlugin] {
    let names = Array(Set(everything.map(\.plugin))).sorted()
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
  #endif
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
