#if os(macOS) || os(Linux)
import Foundation

/// Runs a short-lived tool on the host for Harmony itself, not for an App
/// (an App's processes go through `process.run`, HSRCapabilityRouter): the
/// script compiler asks swiftly and Xcode where its toolchain is with it
/// (HSRSwiftToolchains). The tool is found on the person's login `PATH` and
/// runs with their login environment (HSRLoginEnvironment).
enum HSRHostProcess {
  /// Runs `executable` with `arguments` and `environment` added to the login
  /// environment; answers its exit status and its output and errors together.
  ///
  /// - Throws: ``HSRCapabilityError/executableUnavailable(_:)`` when the
  ///   login `PATH` has no such tool, or the error starting it.
  @Sendable static func run(_ executable: String, _ arguments: [String], _ environment: [String: String]) throws
    -> HSRCommandResult
  {
    guard
      let url = HSRLoginEnvironment.path.lazy
        .map({ URL(filePath: $0).appending(path: executable) })
        .first(where: { FileManager.default.isExecutableFile(atPath: $0.path(percentEncoded: false)) })
    else { throw HSRCapabilityError.executableUnavailable(executable) }
    let process = Process()
    process.executableURL = url
    process.arguments = arguments
    process.environment = HSRLoginEnvironment.values.merging(environment) { _, added in added }
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    process.standardInput = FileHandle.nullDevice
    try process.run()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return HSRCommandResult(exitCode: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
  }
}
#endif
