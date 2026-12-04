import Foundation
import HarmonyTunnelConfiguration

/// The macOS app: a SwiftPM product assembled into a signed `.app` bundle
/// and installed in `~/Applications`, with the tunnel's launch agent
/// (`harmony-tunnel`) bundled beside it (docs/DATA.md, Tunnel).
///
/// Settings (from the environment): `HARMONY_APP_PRODUCT` (default
/// `Harmony`), `HARMONY_BUNDLE_ID`, `HARMONY_APP_VERSION`,
/// `HARMONY_SIGNING_IDENTITY` (ad hoc when unset).
public struct MacTarget: DeploymentTarget {
  private let workspace: HarmonyWorkspace
  private let environment: [String: String]
  private let configuration: BuildConfiguration
  private let applications: URL
  private let console: Console

  /// Creates the Mac target, installing into `applications`.
  public init(
    workspace: HarmonyWorkspace,
    environment: [String: String],
    configuration: BuildConfiguration = .debug,
    applications: URL = FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Applications", directoryHint: .isDirectory),
    console: Console
  ) {
    self.workspace = workspace
    self.environment = environment
    self.configuration = configuration
    self.applications = applications
    self.console = console
  }

  public var target: BuildTarget { .mac }

  /// The tunnel agent's product, bundled in `Contents/MacOS`.
  static let tunnelProduct = "harmony-tunnel"
  /// The tunnel agent's launchd label; the app registers
  /// `<label>.plist` with `SMAppService.agent(plistName:)`.
  static let tunnelLabel = TunnelService.appLaunchdLabel

  private var product: String { environment["HARMONY_APP_PRODUCT"].flatMap { $0.isEmpty ? nil : $0 } ?? "Harmony" }

  /// Where the bundle is assembled.
  var bundleDirectory: URL {
    workspace.app.appending(path: ".build/bundle", directoryHint: .isDirectory)
  }

  var appBundle: AppBundle {
    AppBundle(
      info: InfoPlist(
        bundleIdentifier: environment["HARMONY_BUNDLE_ID"] ?? "im.alight.harmony.mac",
        name: product,
        executable: product,
        version: environment["HARMONY_APP_VERSION"] ?? AppVersion().version,
        build: AppVersion().build
      )
    )
  }

  public func checkAvailable() throws {
    #if !os(macOS)
    throw ToolError.targetUnavailable(target: "mac", reason: "the Mac app can only be built on macOS.")
    #else
    guard FileManager.default.fileExists(atPath: workspace.appManifest.path) else {
      throw ToolError.targetUnavailable(
        target: "mac",
        reason: "\(workspace.appManifest.path) does not exist; the app is not a SwiftPM package yet."
      )
    }
    #endif
  }

  public func build() async throws {
    console("mac: swift build -c \(configuration.rawValue) --product \(product)")
    let build = ["build", "-c", configuration.rawValue, "--product", product]
    try await ProcessRunner.stream(
      Command.xcodeSwift(build, directory: workspace.app),
      to: console
    )
    let products = try await productsFolder(of: build, in: workspace.app)
    let executable = products.appending(path: product, directoryHint: .notDirectory)
    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
      throw ToolError.artifactMissing("the executable \(executable.path)")
    }
    let resources = try FileManager.default.contentsOfDirectoryIfPresent(at: products)
      .filter { $0.pathExtension == "bundle" }
    // The tunnel is always optimized, whatever the app's configuration: its
    // host side of Work scripts (file search, the `hsr.call` answers) runs
    // many times slower unoptimized (PLUGIN_ARCHITECTURE.md, Script speed).
    // It comes from the tunnel package, the same one a standalone tunnel is
    // built from.
    let tunnelBuild = ["build", "-c", BuildConfiguration.release.rawValue, "--product", Self.tunnelProduct]
    console("mac: swift build -c \(BuildConfiguration.release.rawValue) --product \(Self.tunnelProduct) (Tunnel)")
    try await ProcessRunner.stream(Command.xcodeSwift(tunnelBuild, directory: workspace.tunnel), to: console)
    let tunnel = try await productsFolder(of: tunnelBuild, in: workspace.tunnel)
      .appending(path: Self.tunnelProduct, directoryHint: .notDirectory)
    guard FileManager.default.isExecutableFile(atPath: tunnel.path) else {
      throw ToolError.artifactMissing("the executable \(tunnel.path)")
    }
    let agent = LaunchAgentPlist(
      label: Self.tunnelLabel, bundleProgram: "Contents/MacOS/\(Self.tunnelProduct)",
      associatedBundleIdentifiers: [appBundle.info.bundleIdentifier])
    let bundle = try appBundle.assemble(
      executable: executable, resources: resources, helpers: [tunnel], launchAgents: [agent], in: bundleDirectory)
    let chosen = environment["HARMONY_SIGNING_IDENTITY"].flatMap { $0.isEmpty ? nil : $0 }
    let identity: String? = if let chosen { chosen } else { try await CodeSigner.developmentIdentity() }
    let signer = CodeSigner(identity: identity)
    try await signer.sign(bundle, console: console)
    try await shareAlightAccount(bundle, signer: signer)
    console("mac: built \(bundle.path)")
  }

  /// Signs the app once more, alone, with the Keychain groups it needs: its
  /// own, and the Alight Account group every Alight app of the same team
  /// shares, so a person signed in to any Alight app is signed in here
  /// (infrastructure/alight-cloud-services/ACCOUNTS.md). An ad hoc signature
  /// has no team and gets none; such a build cannot keep the account.
  private func shareAlightAccount(_ bundle: URL, signer: CodeSigner) async throws {
    guard let team = try await signer.teamIdentifier(of: bundle) else {
      console("mac: no team identifier; the Alight Account will not be shared")
      return
    }
    let own = "\(team).\(appBundle.info.bundleIdentifier)"
    let account = Self.alightAccountGroup(team: team)
    let groups = [own, account]
    // The account package reads its group from Info.plist, so it follows
    // whichever team signed the app.
    let infoURL = bundle.appending(path: "Contents/Info.plist")
    var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: infoURL), format: nil) as? [String: Any] ?? [:]
    info["AlightAccountKeychainGroup"] = account
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: infoURL, options: .atomic)
    let entitlements: [String: Any] = [
      "application-identifier": own,
      "com.apple.developer.team-identifier": team,
      "keychain-access-groups": groups,
    ]
    let url = bundleDirectory.appending(path: "Harmony.entitlements")
    try PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0).write(to: url, options: .atomic)
    try await signer.sign(bundle, entitlements: url, deep: false, console: console)
  }

  /// The Alight Account group every Alight app signed by `team` shares,
  /// `<team>.im.alight.account`: any team works, a free personal one too.
  static func alightAccountGroup(team: String) -> String { "\(team).im.alight.account" }

  /// The products folder of the `swift build` that `build` names, as
  /// `--show-bin-path` prints it. SwiftPM can print a notice on the same line
  /// first ("Another instance of SwiftPM … is already running …, waiting …"),
  /// so the path is read from where the package's folder begins.
  private func productsFolder(of build: [String], in directory: URL) async throws -> URL {
    let lines = try await ProcessRunner.output(
      of: Command.xcodeSwift(build + ["--show-bin-path"], directory: directory))
    var package = directory.path(percentEncoded: false)
    if package.hasSuffix("/") { package.removeLast() }
    guard let line = lines.last, let start = line.range(of: package, options: .backwards)?.lowerBound else {
      throw ToolError.artifactMissing("the build directory (swift build printed \(lines.last ?? "nothing"))")
    }
    return URL(fileURLWithPath: String(line[start...]), isDirectory: true)
  }

  public func install() async throws {
    let bundle = bundleDirectory.appending(path: appBundle.directoryName, directoryHint: .isDirectory)
    guard FileManager.default.fileExists(atPath: bundle.path) else {
      throw ToolError.artifactMissing(bundle.path)
    }
    let destination = applications.appending(path: appBundle.directoryName, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
    try FileManager.default.removeItemIfPresent(at: destination)
    try FileManager.default.copyItem(at: bundle, to: destination)
    console("mac: installed \(destination.path)")
    // The installed tunnel builds the modules Work scripts link against now,
    // so its first script does not wait for them.
    let tunnel = destination.appending(path: "Contents/MacOS/\(Self.tunnelProduct)", directoryHint: .notDirectory)
    console("mac: preparing the script modules")
    try await ProcessRunner.stream(Command(executable: tunnel.path, arguments: ["--prepare-scripts"]), to: console)
  }
}
