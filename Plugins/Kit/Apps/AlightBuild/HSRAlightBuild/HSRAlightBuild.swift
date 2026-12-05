// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAlightBuild`
// module's interface from it, and the App's plugin shares its types.

/// An ABS compiler and the exact Swift SDK it must use together.
public struct HSRBuildOutpost: Codable, Sendable, Equatable {
  /// Optional paired MeshScale name. Otherwise ABS selects a ready peer.
  public let host: String?
  /// Optional digest. Otherwise ABS pins the newest compatible iPhoneOS SDK.
  public let runtime: String?
  /// Include unlanded edits across the package graph only when explicitly requested.
  public let includeGraphEdits: Bool

  /// Selects a clean build by default. Edited builds require an outpost that accepts edits.
  public init(host: String? = nil, runtime: String? = nil, includeGraphEdits: Bool = false) {
    self.host = host
    self.runtime = runtime
    self.includeGraphEdits = includeGraphEdits
  }
}

/// The arguments of an Alight Build call, shared by the script API and the
/// App's HSR plugin.
public struct HSRAlightBuildRequest: Codable, Sendable {
  /// The app, as `HSRAlightBuild.apps` names it.
  public var app: String?
  /// `ios`, `mac`, `catalyst`, `server` or `linux`; the app's first target when nil.
  public var platform: String?
  /// Build optimized.
  public var release: Bool
  /// Archive an iOS app as an IPA in iCloud Drive.
  public var ipa: Bool
  /// A keychain signing identity (SHA-1 or name) instead of the manifest's signing.
  public var sign: String?
  /// A provisioning profile file to embed when signing with `sign`.
  public var profile: String?
  /// Sign ad hoc instead of as the manifest says.
  public var adHoc: Bool
  /// Leave the app unsigned instead of as the manifest says.
  public var unsigned: Bool
  /// Where the build writes.
  public var scratchPath: String?
  /// SwiftPM's `--jobs`.
  public var jobs: Int?
  /// Remote iOS compilation. The calling computer still packages and signs.
  public var outpost: HSRBuildOutpost?
  /// More app IDs to build in the same invocation, in the order supplied.
  public var additionalApps: [String]

  public init(
    app: String? = nil, platform: String? = nil, release: Bool = false, ipa: Bool = false, sign: String? = nil,
    profile: String? = nil, adHoc: Bool = false, unsigned: Bool = false, scratchPath: String? = nil, jobs: Int? = nil,
    outpost: HSRBuildOutpost? = nil, additionalApps: [String] = []
  ) {
    self.app = app
    self.platform = platform
    self.release = release
    self.ipa = ipa
    self.sign = sign
    self.profile = profile
    self.adHoc = adHoc
    self.unsigned = unsigned
    self.scratchPath = scratchPath
    self.jobs = jobs
    self.outpost = outpost
    self.additionalApps = additionalApps
  }
}

/// Named tests for app and package targets on an ABS host.
public struct HSRAlightTestRequest: Codable, Sendable {
  /// Catalog app IDs in submission order.
  public let apps: [String]
  /// Workspace-relative package directories, following the apps.
  public let packages: [String]
  /// Named suites or methods separated by a vertical bar.
  public let filter: String
  /// Pin a paired test host, or let ABS choose one.
  public let outpost: String?
  /// Select each app's package by platform. Tests run on the native host.
  public let platform: String?
  /// One through four compiler jobs per package.
  public let jobs: Int
  /// Whether to include reviewed, unlanded dependency edits.
  public let includeGraphEdits: Bool

  /// Request focused tests with no unlanded changes by default.
  public init(
    apps: [String] = [], packages: [String] = [], filter: String, outpost: String? = nil,
    platform: String? = nil, jobs: Int = 2, includeGraphEdits: Bool = false
  ) {
    self.apps = apps
    self.packages = packages
    self.filter = filter
    self.outpost = outpost
    self.platform = platform
    self.jobs = jobs
    self.includeGraphEdits = includeGraphEdits
  }
}

/// Alight Build: builds, tests, packages, signs and installs any Alight app or
/// service with the machine's `alight` command line. Each function takes an
/// optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another machine).
public enum HSRAlightBuild {
  /// The options of `build` and `install`, set in any order:
  /// `HSRAlightBuild.Build().platform("ios").ipa(true)`.
  public struct Build: HSRRequest, Equatable {
    /// `ios`, `mac`, `catalyst`, `server` or `linux`; the app's first target when nil.
    public var platform: String?
    /// Build optimized, in the release configuration.
    public var release: Bool = false
    /// Archive an iOS app as `<name>-<version>-b<build>-unsigned.ipa` in iCloud Drive.
    public var ipa: Bool = false
    /// Sign with this keychain identity (SHA-1 or name) instead of as the manifest says.
    public var sign: String?
    /// A provisioning profile file to embed when signing with `sign`.
    public var profile: String?
    /// Sign ad hoc (no certificate) instead of as the manifest says.
    public var adHoc: Bool = false
    /// Leave the app unsigned instead of as the manifest says.
    public var unsigned: Bool = false
    /// Where the build writes; keep it outside the source tree.
    public var scratchPath: String?
    /// SwiftPM's `--jobs`.
    public var jobs: Int?
    /// Constrain automatic iOS host or SDK selection. Allow at most four jobs.
    public var outpost: HSRBuildOutpost?

    public init() {}
  }

  /// Every app and service Alight Build knows: its id, platforms and summary.
  public static func apps(on machine: String? = nil) throws -> HSRCommandResult {
    try call("list", HSRAlightBuildRequest(), on: machine)
  }

  /// Target selection and optional constraints for focused host tests.
  public struct Test: HSRRequest, Equatable {
    /// Catalog IDs. Entries run before the explicitly supplied packages.
    public var apps: [String] = []
    /// Workspace-relative Swift package paths.
    public var packages: [String] = []
    /// Pin a paired test host instead of discovering one from the pool.
    public var outpost: String?
    /// Select each app's package by platform.
    public var platform: String?
    /// One through four compiler jobs per package.
    public var jobs: Int = 2
    /// Send reviewed edits only when explicitly requested.
    public var includeGraphEdits: Bool = false

    public init() {}
  }

  /// Builds `app`, and with `ipa` packages an iOS app as an IPA in iCloud
  /// Drive: `build("harmony", HSRAlightBuild.Build().platform("ios").ipa(true))`.
  /// A single app returns its output path. With additional apps, each gets an ordered result line.
  public static func build(
    _ app: String, _ request: Build = Build(), additionalApps: [String] = [], on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("build", HSRAlightBuildRequest(
      app: app, platform: request.platform, release: request.release, ipa: request.ipa,
      sign: request.sign, profile: request.profile, adHoc: request.adHoc, unsigned: request.unsigned,
      scratchPath: request.scratchPath, jobs: request.jobs, outpost: request.outpost,
      additionalApps: additionalApps), on: machine)
  }

  /// Run focused suites in up to 32 packages, in order, through one Alight Build invocation.
  public static func test(
    _ request: Test, filter: String, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "alight-build", operation: "test",
      request: HSRAlightTestRequest(
        apps: request.apps, packages: request.packages, filter: filter, outpost: request.outpost,
        platform: request.platform, jobs: request.jobs, includeGraphEdits: request.includeGraphEdits),
      on: machine, as: HSRCommandResult.self)
  }

  /// Builds `app`, then installs it on the machine: a Mac app into
  /// `~/Applications`, a server or tool as its manifest says (Harmony's
  /// `server` restarts the local harmonyd). iOS apps are not installed.
  public static func install(_ app: String, _ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("install", HSRAlightBuildRequest(
      app: app, platform: request.platform, release: request.release, ipa: request.ipa,
      sign: request.sign, profile: request.profile, adHoc: request.adHoc, unsigned: request.unsigned,
      scratchPath: request.scratchPath, jobs: request.jobs, outpost: request.outpost), on: machine)
  }

  private static func call(_ operation: String, _ request: HSRAlightBuildRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "alight-build", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}

