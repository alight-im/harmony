import Foundation
import HarmonyHSR

// Swift Tools' HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): SwiftPM
// operations for the `HSRSwift` script module, run as `swift` host processes
// in the package's folder.
HarmonyHSRPlugin.run { request in
  let input = try JSONDecoder().decode(HSRPackageRequest.self, from: request.payload)
  let arguments = try SwiftToolsArguments.arguments(for: request.operation, input)
  return try JSONEncoder().encode(try HSRProcess.run("swift", arguments, in: input.package ?? "."))
}

/// The `swift` argument arrays of the operations.
enum SwiftToolsArguments {
  static func arguments(for operation: String, _ request: HSRPackageRequest) throws -> [String] {
    switch operation {
    case "resolve", "clean", "describe", "show-dependencies":
      return ["package", operation]
    case "build", "run", "test":
      var arguments = [operation, "--configuration", try HSRToolName.configuration(request.configuration)]
      if let triple = request.triple { arguments += ["--triple", try HSRToolName.checked(triple)] }
      switch operation {
      case "build":
        if let target = request.target { arguments += ["--target", try HSRToolName.checked(target)] }
      case "run":
        if let product = request.product { arguments.append(try HSRToolName.checked(product)) }
        if let program = request.arguments, !program.isEmpty { arguments += ["--"] + program }
      default:
        if let filter = request.filter { arguments += ["--filter", filter] }
      }
      return arguments
    default:
      throw HSRToolError.unsupported(app: "Swift Tools", operation: operation)
    }
  }
}
