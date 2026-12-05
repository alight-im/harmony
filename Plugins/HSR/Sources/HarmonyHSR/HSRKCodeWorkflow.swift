/// Validates the script selection separately from arguments passed to that script.
/// The caller cannot select a different project, a KCode subcommand or a toolchain.
public enum HSRKCodeWorkflow {
  /// Foreground operations resolve their named script in the receiving Work folder.
  public enum Operation: String, Sendable {
    case workflow, absWorkflow
  }

  /// Only a workflow name is interpreted by KCode. The rest follows the terminator.
  public static func arguments(for payload: [String]) throws -> [String] {
    guard let name = payload.first else { throw HSRToolError.invalidName("workflow") }
    return try arguments(name: name, options: [], script: payload.dropFirst())
  }

  /// ABS options are separate from the literal arguments the project script receives.
  public static func arguments(for request: HSRKCode.ABSWorkflow) throws -> [String] {
    var options = ["--build-system", "abs"]
    if let peer = request.outpost { options += ["--outpost", try HSRKCodeOutpost.peer(peer)] }
    if request.includeGraphEdits { options.append("--include-graph-edits") }
    return try arguments(name: request.name, options: options, script: request.arguments[...])
  }

  private static func arguments(name: String, options: [String], script: ArraySlice<String>) throws -> [String] {
    let checked = try checkedName(name)
    guard script.count <= 255, script.allSatisfy({ !$0.utf8.contains(0) }),
      script.reduce(checked.utf8.count, { $0 + $1.utf8.count }) <= 32 * 1024
    else { throw HSRToolError.invalidName("workflow") }
    return ["workflow", checked] + options + ["--"] + script
  }

  static func checkedName(_ name: String) throws -> String {
    guard (1...80).contains(name.utf8.count), name.first?.isLetter == true,
      name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
    else { throw HSRToolError.invalidName("workflow") }
    return name
  }
}
