#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif
import HarmonyHSR

// Cargo Tools' HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): Cargo
// operations for the `HSRCargo` script module, run as host processes in the
// crate's folder, through `rustup run` for a request's toolchain, and the
// toolchain and target lists (HSRCargoToolsOperations).
HarmonyHSRPlugin.run { request in
  try HSRCargoToolsOperations { command, directory in
    // Listing changes nothing; the rest builds or runs a package. Without a
    // named toolchain, rustup may install the one the folder asks for.
    try HSRProcess.run(
      command.executable, command.arguments, in: directory, environment: command.environment,
      readOnly: request.operation == "toolchains"
        || (request.operation == "targets" && command.arguments.contains("--toolchain")))
  }.handle(request.operation, payload: request.payload)
}
