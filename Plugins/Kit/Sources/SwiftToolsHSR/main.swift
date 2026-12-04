#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// Swift Tools' HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): SwiftPM
// operations for the `HSRSwift` script module, run as host processes in the
// package's folder with the request's toolchain (`swift` on the login PATH,
// `swiftly run swift`, or Xcode's through `xcrun`), and the toolchain and
// SDK lists (HSRSwiftToolsOperations).
HarmonyHSRPlugin.run { request in
  try HSRSwiftToolsOperations { command, directory in
    // Listing changes nothing; the rest builds, runs or evaluates a package.
    try HSRProcess.run(
      command.executable, command.arguments, in: directory, environment: command.environment,
      readOnly: ["toolchains", "sdks"].contains(request.operation))
  }.handle(request.operation, payload: request.payload)
}
