import Foundation
import KwiftBundle
import KwiftBundleApple

/// The iOS app, built and packaged by KwiftBundle: SwiftPM builds the app
/// package's `HarmonyiOS` product for `arm64-apple-ios` against the iPhoneOS
/// SDK, and the app is laid out as `Payload/HarmonyiOS.app` with an
/// `Info.plist` generated from `HarmonyiOSApp`. The app is sealed ad hoc with
/// its entitlements (no certificate, no Apple account), which installers keep
/// when they sign it again; nothing installs it on a device from here.
public struct IOSTarget: DeploymentTarget {
  private let workspace: HarmonyWorkspace
  private let configuration: BuildConfiguration
  private let console: Console
  private let scratchPath: URL?

  /// Creates the iOS target; the build writes under `scratchPath`, or the app
  /// package's `.build/kwift-bundle` without one.
  public init(
    workspace: HarmonyWorkspace,
    configuration: BuildConfiguration = .debug,
    console: Console,
    scratchPath: URL? = nil
  ) {
    self.workspace = workspace
    self.configuration = configuration
    self.console = console
    self.scratchPath = scratchPath
  }

  public var target: BuildTarget { .ios }

  /// Where the build writes: SwiftPM's scratch path and the assembled app.
  var workDirectory: URL {
    scratchPath ?? workspace.app.appending(path: ".build/kwift-bundle", directoryHint: .isDirectory)
  }

  /// The folder the IPA holds, containing `Payload/`.
  var packageDirectory: URL { workDirectory.appending(path: "package", directoryHint: .isDirectory) }

  /// The assembled app.
  var builtApp: URL {
    packageDirectory.appending(path: "Payload/\(HarmonyiOSApp.product).app", directoryHint: .isDirectory)
  }

  public func checkAvailable() throws {
    guard FileManager.default.fileExists(atPath: workspace.appManifest.path) else {
      throw ToolError.targetUnavailable(
        target: "ios",
        reason: "\(workspace.appManifest.path) does not exist; the app is not a SwiftPM package yet."
      )
    }
  }

  private var bundler: Bundler {
    Bundler(format: AppleFormat(options: HarmonyiOSApp.appleOptions), signer: CodesignSigner(identity: .adHoc))
  }

  public func build() async throws {
    let app = HarmonyiOSApp.description(version: AppVersion())
    console("ios: swift build \(app.executable.product) for arm64-apple-ios\(HarmonyiOSApp.minimumOS) (\(configuration.rawValue))")
    let kwiftConfiguration: KwiftBundle.BuildConfiguration = configuration == .release ? .release : .debug
    let output = try await bundler.build(
      app, package: workspace.app, configuration: kwiftConfiguration, workDirectory: workDirectory, jobs: 4)
    _ = try await bundler.assemble(app, from: output, into: packageDirectory)
    console("ios: assembled \(builtApp.path(percentEncoded: false)), \(app.version.marketing) build \(app.version.build)")
  }

  public func install() async throws {
    throw ToolError.targetUnavailable(
      target: "ios", reason: "nothing installs the iOS app from here; build the unsigned IPA with `harmony build ios --ipa`.")
  }
}

extension IOSTarget {
  /// The user's iCloud Drive.
  private static var iCloudDrive: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
  }

  /// `CFBundleShortVersionString` and `CFBundleVersion` of the built app.
  func version() throws -> (version: String, build: String) {
    let info = try PropertyListValue(propertyList: Data(contentsOf: builtApp.appending(path: "Info.plist")))
    guard case .dictionary(let keys) = info,
      case .string(let version)? = keys["CFBundleShortVersionString"],
      case .string(let build)? = keys["CFBundleVersion"]
    else { throw ToolError.artifactMissing("CFBundleShortVersionString/CFBundleVersion in \(builtApp.path)/Info.plist") }
    return (version, build)
  }

  /// The IPA's file name: the build number is the build minute, so a name is
  /// never reused (docs/apps CLI, Builds).
  static func ipaName(version: String, build: String) -> String {
    "HarmonyiOS-\(version)-b\(build)-unsigned.ipa"
  }

  /// Archives the built app as an IPA (no certificate: see the type) in
  /// iCloud Drive as `HarmonyiOS-<version>-b<build>-unsigned.ipa`. Returns it.
  public func ipa() async throws -> URL {
    guard FileManager.default.fileExists(atPath: builtApp.path(percentEncoded: false)) else {
      throw ToolError.artifactMissing(builtApp.path(percentEncoded: false))
    }
    let (version, build) = try version()
    let name = Self.ipaName(version: version, build: build)
    let destination = Self.iCloudDrive.appending(path: name)
    console("ios: packaging \(name)")
    try ZipArchive.write(contentsOf: packageDirectory, to: destination)
    console("ios: copied to iCloud Drive as \(name)")
    return destination
  }
}
