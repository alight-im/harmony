#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// Alight Build's HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): runs
// the machine's `alight` command line for the `HSRAlightBuild` script
// module, as host processes, with arguments as an array, never a shell.
HarmonyHSRPlugin.run { request in
  let input = try HSRWire.decode(HSRAlightBuildRequest.self, from: request.payload)
  let invocation = try AlightBuildInvocation.make(operation: request.operation, request: input)
  return try HSRWire.encode(HSRProcess.run("alight", invocation.arguments, timeoutSeconds: invocation.timeoutSeconds, readOnly: request.operation == "list"))
}

/// The `alight` arguments of an operation and how long it may run.
struct AlightBuildInvocation: Equatable {
  var arguments: [String]
  var timeoutSeconds: Int64

  static func make(operation: String, request: HSRAlightBuildRequest) throws -> Self {
    switch operation {
    case "list":
      return Self(arguments: ["list"], timeoutSeconds: 60)
    case "build", "install":
      guard let app = request.app else { throw HSRToolError.missingArgument("app") }
      var arguments = [operation, try HSRToolName.checked(app)]
      if let platform = request.platform { arguments += ["--platform", try HSRToolName.checked(platform)] }
      if request.release { arguments.append("--release") }
      if request.ipa { arguments.append("--ipa") }
      if let sign = request.sign { arguments += ["--sign", try plain(sign, "sign")] }
      if let profile = request.profile { arguments += ["--profile", try plain(profile, "profile")] }
      if request.adHoc { arguments.append("--ad-hoc") }
      if request.unsigned { arguments.append("--unsigned") }
      if let scratchPath = request.scratchPath { arguments += ["--scratch-path", try plain(scratchPath, "scratchPath")] }
      if let jobs = request.jobs { arguments += ["--jobs", String(jobs)] }
      // A whole app from scratch can take most of an hour.
      return Self(arguments: arguments, timeoutSeconds: 3_600)
    default:
      throw HSRToolError.unsupported(app: "Alight Build", operation: operation)
    }
  }

  /// `value` when it cannot be read as an option.
  private static func plain(_ value: String, _ name: String) throws -> String {
    guard !value.isEmpty, !value.hasPrefix("-") else { throw HSRToolError.missingArgument(name) }
    return value
  }
}
