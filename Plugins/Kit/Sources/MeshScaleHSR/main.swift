#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// MeshScale's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): controls
// the `meshscale` command line for the `HSRMeshScale` script module, run as
// host processes. Credentials ride in the process's environment
// (`MESH_SETUP_KEY` and friends), never in its argument list, so they do
// not appear in the host's process list.
HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRMeshScaleRequest.self, from: request.payload)
  let command = try MeshScaleCommands.command(for: request.operation, input)
  let result = try HSRProcess.run("meshscale", command.arguments, environment: command.environment, readOnly: command.readOnly)
  return try HSRWire.encode(
    MeshScalePages.page(result, operation: request.operation, page: input.page ?? 1))
}

/// The `meshscale` invocation an operation maps to: argument array plus
/// the environment the process runs with (its credentials).
struct MeshScaleInvocation {
  var arguments: [String]
  var environment: [String: String]
  /// Whether it only reads, from the mesh this computer is in: a call to a
  /// management server the script names would carry a sign-in there.
  var readOnly: Bool { [["status"], ["peers"], ["federation", "list"]].contains(arguments) && environment.isEmpty }
}

/// The `meshscale` argument arrays and environments of the operations.
enum MeshScaleCommands {
  static func command(for operation: String, _ request: HSRMeshScaleRequest) throws -> MeshScaleInvocation {
    var environment: [String: String] = [:]
    if let setupKey = request.setupKey { environment["MESH_SETUP_KEY"] = setupKey }
    if let tcsToken = request.tcsToken { environment["MESH_TCS_TOKEN"] = tcsToken }
    if let management = request.management { environment["MESH_MANAGEMENT"] = management }
    if let secret = request.secret { environment["MESH_FED_SECRET"] = secret }

    switch operation {
    case "status", "peers", "up", "down":
      return MeshScaleInvocation(arguments: [operation], environment: environment)
    case "enroll":
      var arguments = ["enroll"]
      if let name = request.name {
        arguments += ["--name", try HSRToolName.checked(name)]
      }
      if request.force { arguments.append("--force") }
      return MeshScaleInvocation(arguments: arguments, environment: environment)
    case "setup-key":
      let label = try request.name.map { try HSRToolName.checked($0) } ?? "agent"
      return MeshScaleInvocation(arguments: ["setup-key", label], environment: environment)
    case "federation.request":
      guard let endpoint = request.endpoint, !endpoint.isEmpty, !endpoint.hasPrefix("-")
      else { throw HSRToolError.missingArgument("endpoint") }
      return MeshScaleInvocation(
        arguments: ["federation", "request", "--endpoint", endpoint], environment: environment)
    case "federation.list":
      return MeshScaleInvocation(arguments: ["federation", "list"], environment: environment)
    default:
      throw HSRToolError.unsupported(app: "MeshScale", operation: operation)
    }
  }
}

/// Long answers (status, peers, federation lists) come a page at a time, so
/// a model reads what it needs and asks for more — the same paging
/// `CairnHSR` uses.
enum MeshScalePages {
  /// Lines per page.
  static let lines = 40

  static func page(_ result: HSRCommandResult, operation: String, page: Int) -> HSRCommandResult {
    let all = result.output.split(separator: "\n", omittingEmptySubsequences: false)
    let pages = max(1, (all.count + lines - 1) / lines)
    guard pages > 1 else { return result }
    let current = min(max(1, page), pages)
    let shown = all[((current - 1) * lines)..<min(all.count, current * lines)].joined(separator: "\n")
    let name = operation.split(separator: ".", omittingEmptySubsequences: false).joined()
    var footer = "\n[Page \(current) of \(pages), \(all.count) lines"
    footer += current < pages ? ": call HSRMeshScale.\(name)(…, page: \(current + 1)) for more]" : "]"
    return HSRCommandResult(exitCode: result.exitCode, output: shown + footer)
  }
}
