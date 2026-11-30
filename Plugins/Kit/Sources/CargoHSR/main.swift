import Foundation
import HarmonyHSR

// Cargo Tools' HSR plugin (PLUGIN_ARCHITECTURE.md, Harmony's Apps): Cargo
// operations for the `HSRCargo` script module, run as host processes in the
// crate's folder, through `rustup run` for a request's toolchain, and the
// toolchain and target lists (HSRCargoToolsOperations).
HarmonyHSRPlugin.run { request in
  try HSRCargoToolsOperations { command, directory in
    try HSRProcess.run(command.executable, command.arguments, in: directory, environment: command.environment)
  }.handle(request.operation, payload: request.payload)
}
