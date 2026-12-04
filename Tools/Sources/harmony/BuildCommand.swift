import ArgumentParser
import Foundation
import HarmonyManagement

/// `harmony build`: rebuilds targets without restarting or installing.
struct BuildCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "build", abstract: "Rebuild server, mac, catalyst and/or ios (all when none is named).")

  @Argument(help: "Targets: server, mac, catalyst, ios.")
  var targets: [BuildTarget] = []

  @Flag(help: "Build optimized, in the release configuration, instead of debug.")
  var release = false

  @Flag(help: "After building, package the iOS app as an unsigned IPA copied to iCloud Drive under a unique name.")
  var ipa = false

  @Option(help: "Where the iOS build writes; the app package's .build/kwift-bundle without one.", completion: .directory)
  var scratchPath: String?

  func run() async throws {
    let configuration: BuildConfiguration = release ? .release : .debug
    let scratch = scratchPath.map { URL(filePath: $0, directoryHint: .isDirectory) }
    try await HarmonyTool().deployer(configuration: configuration, scratchPath: scratch).build(targets)
    if ipa { _ = try await HarmonyTool().iosTarget(configuration: configuration, scratchPath: scratch).ipa() }
  }
}
