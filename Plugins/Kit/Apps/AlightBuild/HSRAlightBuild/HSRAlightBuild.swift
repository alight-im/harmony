// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRAlightBuild`
// module's interface from it, and the App's plugin shares its types.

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

  public init(
    app: String? = nil, platform: String? = nil, release: Bool = false, ipa: Bool = false, sign: String? = nil,
    profile: String? = nil, adHoc: Bool = false, unsigned: Bool = false, scratchPath: String? = nil, jobs: Int? = nil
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
  }
}

/// Alight Build: builds, packages, signs and installs any Alight app or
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

    public init() {}
  }

  /// Every app and service Alight Build knows: its id, platforms and summary.
  public static func apps(on machine: String? = nil) throws -> HSRCommandResult {
    try call("list", HSRAlightBuildRequest(), on: machine)
  }

  /// Builds `app`, and with `ipa` packages an iOS app as an IPA in iCloud
  /// Drive: `build("harmony", HSRAlightBuild.Build().platform("ios").ipa(true))`.
  /// The output's last line is the IPA, the app or the executable.
  public static func build(_ app: String, _ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("build", request.wire(app: app), on: machine)
  }

  /// Builds `app`, then installs it on the machine: a Mac app into
  /// `~/Applications`, a server or tool as its manifest says (Harmony's
  /// `server` restarts the local harmonyd). iOS apps are not installed.
  public static func install(_ app: String, _ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("install", request.wire(app: app), on: machine)
  }

  private static func call(_ operation: String, _ request: HSRAlightBuildRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "alight-build", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}

extension HSRAlightBuild.Build {
  /// The wire request for `app`.
  func wire(app: String) -> HSRAlightBuildRequest {
    HSRAlightBuildRequest(
      app: app, platform: platform, release: release, ipa: ipa, sign: sign, profile: profile, adHoc: adHoc,
      unsigned: unsigned, scratchPath: scratchPath, jobs: jobs)
  }
}
