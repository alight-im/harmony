import Foundation
import HarmonyHSR
import HarmonyTunnelAgent
import Logging

// `harmony-tunnel`: the launch agent the Mac app registers when the person
// turns the tunnel on (docs/DATA.md, Tunnel). launchd starts it at login and
// keeps it running, whether the app is open or not.

// Production's store still uses legacy numeric keys while its migration is
// pending. Match it before any replica or sync state opens.
precondition(setenv("KWIFTDB_TEMPORARY_LEGACY_NUMBER_KEYS", "1", 1) == 0, "could not enable legacy numeric keys")

#if canImport(Darwin)
// Where the agent's log goes: launchd hands a bundled agent `/dev/null` for
// its output, and its plist cannot name a path in the person's home, so the
// agent writes its own log under `~/Library/Logs/Harmony`. A log past
// ``tunnelLogLimit`` starts over at launch, so it never grows without end.
// On Linux the service manager captures stderr instead.
let tunnelLog = URL.libraryDirectory.appending(path: "Logs/Harmony/tunnel.log")
let tunnelLogLimit = 5 * 1024 * 1024
#endif

// `harmony-tunnel --prepare-scripts`: builds the modules Work scripts link
// against for this build and exits, so they are ready before the first
// script (`harmony install mac` runs it after installing).
if CommandLine.arguments.contains("--prepare-scripts") {
  let started = ContinuousClock.now
  do {
    try await HSRScriptCompiler.shared.warmUp()
    print("scripts ready in \(ContinuousClock.now - started)")
    exit(0)
  } catch {
    FileHandle.standardError.write(Data("could not prepare the script modules: \(error)\n".utf8))
    exit(1)
  }
}

#if canImport(Darwin)
do {
  try FileManager.default.createDirectory(
    at: tunnelLog.deletingLastPathComponent(), withIntermediateDirectories: true)
  // The first launch has no log yet, which is an empty one.
  let size =
    FileManager.default.fileExists(atPath: tunnelLog.path)
    ? try FileManager.default.attributesOfItem(atPath: tunnelLog.path)[.size] as? Int ?? 0 : 0
  let mode = size > tunnelLogLimit ? "w" : "a"
  if freopen(tunnelLog.path, mode, stderr) != nil { setvbuf(stderr, nil, _IOLBF, 0) }
} catch {
  // The log file is unusable; logging goes to launchd's output, which is
  // all that is left, and says why.
  FileHandle.standardError.write(Data("could not open the tunnel log \(tunnelLog.path): \(error)\n".utf8))
}
#endif

let logger = Logger(label: "harmony.tunnel")
do {
  try await TunnelAgent(logger: logger).run()
} catch {
  logger.error("tunnel stopped", metadata: ["error": "\(error)"])
  exit(1)
}
