import Foundation

/// The Mac Catalyst app, built for the Mac Catalyst runtime and installed in
/// `~/Applications` as a separate app from the native macOS build.
public struct CatalystTarget: DeploymentTarget {
  private let workspace: HarmonyWorkspace
  private let environment: [String: String]
  private let configuration: BuildConfiguration
  private let applications: URL
  private let console: Console

  private static let executable = "Harmony"
  private static let iOSMinimumVersion = "27.0"

  /// Creates the Catalyst target, installing into `applications`.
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

  public var target: BuildTarget { .catalyst }

  private var name: String {
    environment["HARMONY_CATALYST_APP_PRODUCT"].flatMap { $0.isEmpty ? nil : $0 } ?? "Harmony Catalyst"
  }

  private var bundleDirectory: URL {
    workspace.app.appending(path: ".build/catalyst-bundle", directoryHint: .isDirectory)
  }

  private var appBundle: AppBundle {
    AppBundle(
      info: InfoPlist(
        bundleIdentifier: environment["HARMONY_CATALYST_BUNDLE_ID"] ?? "ai.sunday.SundayAI.catalyst",
        name: name,
        executable: Self.executable,
        version: environment["HARMONY_APP_VERSION"] ?? AppVersion().version,
        build: AppVersion().build,
        minimumSystemVersion: Self.iOSMinimumVersion,
        platform: .macCatalyst
      )
    )
  }

  private var triple: String {
    #if arch(arm64)
      "arm64-apple-ios\(Self.iOSMinimumVersion)-macabi"
    #elseif arch(x86_64)
      "x86_64-apple-ios\(Self.iOSMinimumVersion)-macabi"
    #else
      "arm64-apple-ios\(Self.iOSMinimumVersion)-macabi"
    #endif
  }

  private var buildArguments: [String] {
    [
      "build", "-c", configuration.rawValue, "--product", Self.executable,
      "--triple", triple, "--build-path", ".build/catalyst",
    ]
  }

  public func checkAvailable() throws {
    #if !os(macOS)
      throw ToolError.targetUnavailable(target: "catalyst", reason: "Mac Catalyst can only be built on macOS.")
    #else
      guard FileManager.default.fileExists(atPath: workspace.appManifest.path) else {
        throw ToolError.targetUnavailable(
          target: "catalyst",
          reason: "\(workspace.appManifest.path) does not exist; the app is not a SwiftPM package yet."
        )
      }
    #endif
  }

  public func build() async throws {
    console("catalyst: swift \(buildArguments.joined(separator: " "))")
    try await ProcessRunner.stream(
      Command.xcodeSwift(buildArguments, directory: workspace.app),
      to: console
    )
    let binPath = try await ProcessRunner.output(
      of: Command.xcodeSwift(buildArguments + ["--show-bin-path"], directory: workspace.app)
    ).last
    guard let binPath else { throw ToolError.artifactMissing("the Catalyst build directory") }
    let reportedProducts = URL(fileURLWithPath: binPath, isDirectory: true)
    let catalystProducts = reportedProducts.deletingLastPathComponent().appending(
      path: "\(reportedProducts.lastPathComponent)-maccatalyst", directoryHint: .isDirectory)
    let products = FileManager.default.isExecutableFile(
      atPath: catalystProducts.appending(path: Self.executable, directoryHint: .notDirectory).path)
      ? catalystProducts : reportedProducts
    let executable = products.appending(path: Self.executable, directoryHint: .notDirectory)
    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
      throw ToolError.artifactMissing("the Catalyst executable \(executable.path)")
    }
    let resources = try FileManager.default.contentsOfDirectoryIfPresent(at: products)
      .filter { $0.pathExtension == "bundle" }
    let bundle = try appBundle.assemble(executable: executable, resources: resources, in: bundleDirectory)
    let chosen = environment["HARMONY_SIGNING_IDENTITY"].flatMap { $0.isEmpty ? nil : $0 }
    let identity: String? = if let chosen { chosen } else { try await CodeSigner.developmentIdentity() }
    guard let identity else {
      throw ToolError.targetUnavailable(
        target: "catalyst",
        reason: "an Apple Development signing identity is required for Keychain access"
      )
    }
    let signer = CodeSigner(identity: identity)
    try await signer.sign(bundle, console: console)
    guard let teamIdentifier = try await signer.teamIdentifier(of: bundle) else {
      throw ToolError.targetUnavailable(
        target: "catalyst",
        reason: "the signing identity does not provide a team identifier for Keychain access"
      )
    }
    let accessGroup = "\(teamIdentifier).\(appBundle.info.bundleIdentifier)"
    let entitlements: [String: Any] = [
      "application-identifier": accessGroup,
      "com.apple.developer.team-identifier": teamIdentifier,
      "keychain-access-groups": [accessGroup],
    ]
    let entitlementsURL = bundleDirectory.appending(path: "HarmonyCatalyst.entitlements")
    let entitlementsData = try PropertyListSerialization.data(
      fromPropertyList: entitlements, format: .xml, options: 0)
    try entitlementsData.write(to: entitlementsURL, options: .atomic)
    try await signer.sign(bundle, entitlements: entitlementsURL, console: console)
    console("catalyst: built \(bundle.path)")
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
    console("catalyst: installed \(destination.path)")
  }
}
