import Foundation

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
  static let tunnelLabel = "ai.sunday.harmony.tunnel"

  private var product: String { environment["HARMONY_APP_PRODUCT"].flatMap { $0.isEmpty ? nil : $0 } ?? "Harmony" }

  /// Where the bundle is assembled.
  var bundleDirectory: URL {
    workspace.app.appending(path: ".build/bundle", directoryHint: .isDirectory)
  }

  var appBundle: AppBundle {
    AppBundle(
      info: InfoPlist(
        bundleIdentifier: environment["HARMONY_BUNDLE_ID"] ?? "ai.sunday.SundayAI.mac",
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
    let binPath = try await ProcessRunner.output(
      of: Command.xcodeSwift(build + ["--show-bin-path"], directory: workspace.app)
    ).last
    guard let binPath else { throw ToolError.artifactMissing("the build directory") }
    let products = URL(fileURLWithPath: binPath, isDirectory: true)
    let executable = products.appending(path: product, directoryHint: .notDirectory)
    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
      throw ToolError.artifactMissing("the executable \(executable.path)")
    }
    let resources = try FileManager.default.contentsOfDirectoryIfPresent(at: products)
      .filter { $0.pathExtension == "bundle" }
    console("mac: swift build -c \(configuration.rawValue) --product \(Self.tunnelProduct)")
    try await ProcessRunner.stream(
      Command.xcodeSwift(
        ["build", "-c", configuration.rawValue, "--product", Self.tunnelProduct], directory: workspace.app),
      to: console
    )
    let tunnel = products.appending(path: Self.tunnelProduct, directoryHint: .notDirectory)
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
    try await CodeSigner(identity: identity).sign(bundle, console: console)
    console("mac: built \(bundle.path)")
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
