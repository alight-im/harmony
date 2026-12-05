// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One HSR function, or one group of an App's functions, as tool search and
/// loading answer it (PLUGIN_ARCHITECTURE.md, Tool discovery).
public struct HSRToolInfo: Codable, Sendable, Equatable, CustomStringConvertible {
  /// The name as a script calls it, such as `HSR.files.read`; a group's as
  /// it is loaded, such as `HSRAWS.EC2`.
  public var name: String
  /// The script module it is imported from, such as `HSRSwift`; `HSR` for
  /// the base runtime's, which need no import.
  public var plugin: String
  /// The function's full signature; empty for a group.
  public var header: String
  /// What it does, or what the group holds.
  public var description: String
  /// For a group, how many functions it has; nil for a function.
  public var functions: Int?
  /// The group a loaded function came with; nil when it was named itself.
  public var group: String?
  /// The declarations of the data types its header uses, and theirs in
  /// turn: their exact field names, so they are never guessed. Nil for a
  /// group, and for a function loaded with its whole group (describe it to
  /// see them).
  public var types: [String]?
  /// Declared by the current Work folder. A script may inspect the function
  /// locally, but its metadata never becomes an installed App instruction.
  public var projectExtension: Bool?

  public init(
    name: String, plugin: String, header: String, description: String, functions: Int? = nil, group: String? = nil,
    types: [String]? = nil
  ) {
    self.name = name
    self.plugin = plugin
    self.header = header
    self.description = description
    self.functions = functions
    self.group = group
    self.types = types
  }

  /// Whether this is a group rather than a function.
  public var isGroup: Bool { functions != nil }
}

/// What tool search answers: the best matches and how many there were.
public struct HSRToolSearchAnswer: Codable, Sendable, Equatable {
  public var tools: [HSRToolInfo]
  /// Every match, of which ``tools`` are the first.
  public var total: Int

  public init(tools: [HSRToolInfo], total: Int) {
    self.tools = tools
    self.total = total
  }

  /// The most matches a search answers.
  public static let limit = 30
}

/// The marker line `HSR.loadTools` writes, which the computer's agent takes
/// out of the script's output and reports with the call's answer.
public enum HSRLoadedToolsMarker {
  public static let prefix = "\u{1E}hsr-loaded-tools:"
}

/// Tool discovery for a script (PLUGIN_ARCHITECTURE.md, Tool discovery).
///
/// These answer the model what they find, and why they failed, rather than
/// throw, so a call needs no `try` and no ``Show``.
extension HSR {
  /// Answers the HSR functions and groups whose name or description holds
  /// every word of `query`, each with its header and description; a group
  /// is listed as one entry, loaded with ``loadTools(_:)`` by its name.
  public static func searchTools(_ query: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.search", request: [query], as: HSRToolSearchAnswer.self)
      guard !found.tools.isEmpty else {
        print("No HSR function or group matches \"\(query)\".")
        return
      }
      for tool in found.tools { print(Self.line(tool)) }
      if found.total > found.tools.count {
        print("… \(found.total - found.tools.count) more match; add words to narrow the search.")
      }
    } catch {
      print("Searching HSR functions failed: \(error)")
    }
  }

  /// Answers the header and description of the function a script calls by
  /// `name`, or what the group `name` holds, without loading it.
  public static func describeTool(_ name: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.describe", request: [name], as: [HSRToolInfo].self)
      guard let tool = found.first else {
        print("There is no HSR function or group named \(name).")
        return
      }
      print(Self.line(tool))
    } catch {
      print("Describing \(name) failed: \(error)")
    }
  }

  /// Loads functions, or whole groups (`"HSRAWS.EC2"`), by name for the
  /// rest of the conversation and answers each one's header (and a
  /// function's description); call them in a later script, importing their
  /// module. A name that is neither is reported and the others still load.
  /// Project functions are shown here only, scoped to this Work folder.
  public static func loadTools(_ names: [String]) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.load", request: names, as: [HSRToolInfo].self)
      let known = Set(found.map { $0.group ?? $0.name })
      let unknown = names.filter { !known.contains($0) }
      if !unknown.isEmpty {
        print("There is no HSR function or group named \(unknown.joined(separator: ", ")); search with HSR.searchTools.")
      }
      guard !found.isEmpty else { return }
      let persistent = Set(found.filter { $0.projectExtension != true }.map { $0.group ?? $0.name })
      if !persistent.isEmpty {
        print(HSRLoadedToolsMarker.prefix + names.filter(persistent.contains).joined(separator: ","))
      }
      var group: String?
      for tool in found {
        if let name = tool.group {
          // A group's functions: headers only, one line each; describeTool
          // gives one's description.
          if name != group {
            group = name
            print("Loaded the group \(name) (import \(tool.plugin)):")
          }
          print("  \(tool.name): \(tool.header)")
        } else {
          group = nil
          print("Loaded " + Self.line(tool))
        }
      }
    } catch {
      print("Loading \(names.joined(separator: ", ")) failed: \(error)")
    }
  }

  /// Loads every ungrouped function of the App `app` (its id, such as
  /// `cairn`), as ``loadTools(_:)`` does for the ones it names, and lists
  /// its groups, which load by name: from the next reply on, the loaded
  /// headers and descriptions are in the prompt. For an App whose work
  /// needs more than its core tools (PLUGIN_ARCHITECTURE.md, Tool discovery).
  /// This also prints project functions without adding them to the prompt.
  public static func loadApp(_ app: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.app", request: [app], as: [HSRToolInfo].self)
      guard !found.isEmpty else {
        print("The App \(app) has no HSR functions, or is not enabled on this computer.")
        return
      }
      let functions = found.filter { !$0.isGroup && $0.projectExtension != true }
      let groups = found.filter(\.isGroup)
      if !functions.isEmpty {
        print(HSRLoadedToolsMarker.prefix + functions.map(\.name).joined(separator: ","))
        print("Loaded \(functions.count) functions of \(app): \(functions.map(\.name).joined(separator: ", "))")
      }
      for tool in found where tool.projectExtension == true { print(Self.line(tool)) }
      if !groups.isEmpty {
        print("Its groups, loaded with HSR.loadTools([\"<group>\"]):")
        for group in groups { print(Self.line(group)) }
      }
    } catch {
      print("Loading the App \(app) failed: \(error)")
    }
  }

  private static func line(_ tool: HSRToolInfo) -> String {
    if let count = tool.functions {
      return "\(tool.name) (group of \(count) functions, import \(tool.plugin)): \(tool.description)"
    }
    let types = (tool.types ?? []).isEmpty ? "" : "\n  Types it uses:\n" + (tool.types ?? []).joined(separator: "\n")
    return "\(tool.name): \(tool.header)\n  \(tool.description)" + types
  }
}
