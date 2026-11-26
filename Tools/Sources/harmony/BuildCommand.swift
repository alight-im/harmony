import ArgumentParser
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

  func run() async throws {
    let configuration: BuildConfiguration = release ? .release : .debug
    try await HarmonyTool().deployer(configuration: configuration).build(targets)
    if ipa { _ = try await HarmonyTool().iosTarget(configuration: configuration).ipa() }
  }
}
