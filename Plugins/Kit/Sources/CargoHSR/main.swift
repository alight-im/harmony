import Foundation
import HarmonyHSR

// Cargo Tools' HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): Cargo
// operations for the `HSRCargo` script module, run as `cargo` host processes
// in the package's folder.
HarmonyHSRPlugin.run { request in
  let input = try JSONDecoder().decode(HSRPackageRequest.self, from: request.payload)
  let arguments = try CargoArguments.arguments(for: request.operation, input)
  return try JSONEncoder().encode(try HSRProcess.run("cargo", arguments, in: input.package ?? "."))
}

/// The `cargo` argument arrays of the operations.
enum CargoArguments {
  static func arguments(for operation: String, _ request: HSRPackageRequest) throws -> [String] {
    var arguments = [operation, "--manifest-path", "Cargo.toml"]
    switch operation {
    case "build", "run", "test":
      if try HSRToolName.configuration(request.configuration) == "release" { arguments.append("--release") }
      if let triple = request.triple { arguments += ["--target", try HSRToolName.checked(triple)] }
      if operation == "test", let name = request.product { arguments += ["--package", try HSRToolName.checked(name)] }
      if operation == "run", let name = request.product { arguments += ["--bin", try HSRToolName.checked(name)] }
      if operation == "run", let program = request.arguments, !program.isEmpty { arguments += ["--"] + program }
      if operation == "test", let filter = request.filter { arguments += ["--", filter] }
    case "clean":
      break
    default:
      throw HSRToolError.unsupported(app: "Cargo Tools", operation: operation)
    }
    return arguments
  }
}
