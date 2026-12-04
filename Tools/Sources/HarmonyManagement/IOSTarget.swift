import Foundation

/// The iOS app, built and installed on a connected device by xtool, which
/// drives SwiftPM, signs with the user's Apple account and installs without
/// Xcode. xtool reads `App/xtool.yml` (`version`, `bundleID` or `orgID`,
/// `product`, `infoPath`, ...).
public struct IOSTarget: DeploymentTarget {
  /// The iOS app identifier declared by the xtool product.
  public static let bundleIdentifier = "im.alight.harmony"

  /// Where to get xtool, shown when it is missing.
  public static let installHint =
    "Install it from https://xtool.sh (macOS: `brew install xtool-org/tap/xtool`), then run `xtool setup`."

  private let workspace: HarmonyWorkspace
  private let environment: [String: String]
  private let configuration: BuildConfiguration
  private let console: Console
  private let path: String?

  /// Creates the iOS target; `environment` may set `HARMONY_IOS_UDID` to pick
  /// a device and `path` overrides where xtool is searched for.
  public init(
    workspace: HarmonyWorkspace,
    environment: [String: String],
    configuration: BuildConfiguration = .debug,
    console: Console,
    path: String? = ProcessInfo.processInfo.environment["PATH"]
  ) {
    self.workspace = workspace
    self.environment = environment
    self.configuration = configuration
    self.console = console
    self.path = path
  }

  public var target: BuildTarget { .ios }

  public func checkAvailable() throws {
    guard FileManager.default.fileExists(atPath: workspace.appManifest.path) else {
      throw ToolError.targetUnavailable(
        target: "ios",
        reason: "\(workspace.appManifest.path) does not exist; the app is not a SwiftPM package yet."
      )
    }
    guard FileManager.default.fileExists(atPath: workspace.xtoolManifest.path) else {
      throw ToolError.targetUnavailable(
        target: "ios",
        reason: "\(workspace.xtoolManifest.path) does not exist; xtool needs it (`version: 1` and a `bundleID` or `orgID`)."
      )
    }
    guard ExecutableLocator.find("xtool", path: path) != nil else {
      throw ToolError.programMissing(name: "xtool", hint: Self.installHint)
    }
  }

  /// Resource bundles a dependency declares but SwiftPM never writes for
  /// iphoneos; xtool's packaging fails unless each exists. swift-crypto's
  /// `CXKCPShims` is one: it has a resource rule and no resources.
  static let emptyResourceBundles = ["swift-crypto_CXKCPShims.bundle"]

  /// Creates the empty bundles in `emptyResourceBundles` where xtool looks.
  func prepareResourceBundles() throws {
    let products = workspace.app.appending(
      path: ".build/out/Products/\(configuration.productFolderName)-iphoneos", directoryHint: .isDirectory)
    for name in Self.emptyResourceBundles {
      try FileManager.default.createDirectory(
        at: products.appending(path: name, directoryHint: .isDirectory),
        withIntermediateDirectories: true)
    }
  }

  /// xtool run as its command-line tool. The `xtool` on `PATH` is often the
  /// app bundle's GUI executable (`xtool.app/Contents/MacOS/xtool`), which
  /// starts a SwiftUI app and never returns unless `XTL_CLI` is set; the
  /// bundle's own `bin/xtool` launcher sets it, so every spawn sets it too.
  static func xtool(_ arguments: [String], in directory: URL, inheritsTerminal: Bool = false) -> Command {
    Command(
      executable: "xtool", arguments: arguments, directory: directory, environment: ["XTL_CLI": "1"],
      inheritsTerminal: inheritsTerminal)
  }

  public func build() async throws {
    try prepareResourceBundles()
    try AppVersion().infoPlist().write(to: workspace.versionInfoPlist, options: .atomic)
    console("ios: xtool dev build --configuration \(configuration.rawValue)")
    try await ProcessRunner.stream(
      Self.xtool(["dev", "build", "--configuration", configuration.rawValue], in: workspace.app),
      to: console
    )
  }

  /// The `.app` xtool wrote to `App/xtool/`.
  func builtApp() throws -> URL {
    let directory = workspace.app.appending(path: "xtool", directoryHint: .isDirectory)
    let apps = try FileManager.default.contentsOfDirectoryIfPresent(at: directory)
    guard let app = apps.first(where: { $0.pathExtension == "app" }) else {
      throw ToolError.artifactMissing("an .app in \(directory.path)")
    }
    return app
  }

  public func install() async throws {
    let app = try builtApp()
    var arguments = ["install", app.path]
    if let udid = environment["HARMONY_IOS_UDID"], !udid.isEmpty {
      arguments += ["--udid", udid]
    }
    console("ios: xtool \(arguments.joined(separator: " "))")
    let command = Self.xtool(arguments, in: workspace.app, inheritsTerminal: true)
    let status = try await ProcessRunner.run(command)
    guard status == 0 else { throw ToolError.commandFailed(command: command.display, status: status) }
  }
}

extension IOSTarget {
  /// The user's iCloud Drive.
  private static var iCloudDrive: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appending(path: "Library/Mobile Documents/com~apple~CloudDocs", directoryHint: .isDirectory)
  }

  /// `CFBundleShortVersionString` and `CFBundleVersion` of a built app.
  private static func version(of app: URL) throws -> (version: String, build: String) {
    let data = try Data(contentsOf: app.appending(path: "Info.plist"))
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
    guard let dictionary = plist as? [String: Any],
      let version = dictionary["CFBundleShortVersionString"] as? String,
      let build = dictionary["CFBundleVersion"] as? String
    else { throw ToolError.artifactMissing("CFBundleShortVersionString/CFBundleVersion in \(app.path)/Info.plist") }
    return (version, build)
  }

  /// Packages the built app as an **unsigned** IPA — xtool's `dev build`
  /// output carries no signature — and copies it to iCloud Drive under the
  /// build's own unique name, `HarmonyiOS-<version>-b<build>-unsigned.ipa`:
  /// the build number is the build minute, so a name is never reused
  /// (docs/CLI.md, Builds). Returns the IPA.
  public func ipa() async throws -> URL {
    let app = try builtApp()
    let (version, build) = try Self.version(of: app)
    let name = "HarmonyiOS-\(version)-b\(build)-unsigned.ipa"

    let temporary = FileManager.default.temporaryDirectory
      .appending(path: "harmony-ipa-\(UUID().uuidString)", directoryHint: .isDirectory)
    let payload = temporary.appending(path: "Payload", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: true)
    defer {
      do { try FileManager.default.removeItemIfPresent(at: temporary) } catch {
        console("ios: could not remove \(temporary.path): \(error)")
      }
    }
    try FileManager.default.copyItem(at: app, to: payload.appending(path: app.lastPathComponent))

    let destination = Self.iCloudDrive.appending(path: name)
    let zipped = temporary.appending(path: name)
    console("ios: packaging unsigned \(name)")
    let zip = Command(executable: "/usr/bin/zip", arguments: ["-q", "-r", zipped.path, "Payload"], directory: temporary)
    let status = try await ProcessRunner.run(zip)
    guard status == 0 else { throw ToolError.commandFailed(command: zip.display, status: status) }
    try FileManager.default.copyItem(at: zipped, to: destination)
    console("ios: copied to iCloud Drive as \(name)")
    return destination
  }
}
