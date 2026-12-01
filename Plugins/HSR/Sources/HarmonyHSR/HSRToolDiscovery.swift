#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One HSR function as tool search and loading answer it.
public struct HSRToolInfo: Codable, Sendable, Equatable, CustomStringConvertible {
  /// The name as a script calls it, such as `HSR.files.read`.
  public var name: String
  /// The plugin it belongs to, such as `HSR` or `HSRSwift`.
  public var plugin: String
  /// The function's full signature.
  public var header: String
  /// What it does.
  public var description: String
}

/// The marker line `HSR.loadTools` prints, which the computer's agent takes
/// out of the script's output and reports with the call's answer.
public enum HSRLoadedToolsMarker {
  public static let prefix = "\u{1E}hsr-loaded-tools:"
}

/// Tool discovery for a script (PLUGIN_ARCHITECTURE.md, Tool discovery).
///
/// These print what they find, and why they failed, rather than throw: the
/// model reads a script's output, and a call needs no `try`.
extension HSR {
  /// Prints the HSR functions whose name or description holds every word of
  /// `query`, each with its header and description.
  public static func searchTools(_ query: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.search", request: [query], as: [HSRToolInfo].self)
      guard !found.isEmpty else {
        print("No HSR function matches \"\(query)\".")
        return
      }
      for tool in found { print(Self.line(tool)) }
    } catch {
      print("Searching HSR functions failed: \(error)")
    }
  }

  /// Prints the header and description of the function a script calls by
  /// `name`, without loading it.
  public static func describeTool(_ name: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.describe", request: [name], as: [HSRToolInfo].self)
      guard let tool = found.first else {
        print("There is no HSR function named \(name).")
        return
      }
      print(Self.line(tool))
    } catch {
      print("Describing \(name) failed: \(error)")
    }
  }

  /// Loads functions by name for the rest of the conversation and prints
  /// each one's header and description; call them in a later script. A
  /// name that is not a function is reported and the others still load.
  public static func loadTools(_ names: [String]) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.describe", request: names, as: [HSRToolInfo].self)
      let known = Set(found.map(\.name))
      let unknown = names.filter { !known.contains($0) }
      if !unknown.isEmpty {
        print("There is no HSR function named \(unknown.joined(separator: ", ")); search with HSR.searchTools.")
      }
      guard !found.isEmpty else { return }
      print(HSRLoadedToolsMarker.prefix + found.map(\.name).joined(separator: ","))
      for tool in found { print("Loaded " + Self.line(tool)) }
    } catch {
      print("Loading \(names.joined(separator: ", ")) failed: \(error)")
    }
  }

  /// Loads every function of the App `app` (its id, such as `cairn`), as
  /// ``loadTools(_:)`` does for the ones it names: from the next reply on,
  /// their headers and descriptions are in the prompt. For an App whose
  /// work needs more than its core tools (PLUGIN_ARCHITECTURE.md, Tool
  /// discovery).
  public static func loadApp(_ app: String) {
    do {
      let found = try HSRRemoteCall.call(plugin: "HSR", operation: "tools.app", request: [app], as: [HSRToolInfo].self)
      guard !found.isEmpty else {
        print("The App \(app) has no HSR functions, or is not enabled on this computer.")
        return
      }
      print(HSRLoadedToolsMarker.prefix + found.map(\.name).joined(separator: ","))
      print("Loaded \(found.count) functions of \(app): \(found.map(\.name).joined(separator: ", "))")
    } catch {
      print("Loading the App \(app) failed: \(error)")
    }
  }

  private static func line(_ tool: HSRToolInfo) -> String {
    "\(tool.name): \(tool.header)\n  \(tool.description)"
  }
}
