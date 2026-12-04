// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRKCode` module's
// interface from it. `KCodeHSR` decodes the fields of its requests.

/// Typed `kcode` operations, answered by the KCode App (`kcode`). Each takes
/// an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another
/// machine). The machine needs `kcode` on PATH.
///
/// A build, run or test takes its options as one request, set in any order:
/// `HSRKCode.Build().product("x").sdk("kios")`.
public enum HSRKCode {
  public enum Configuration: String, Codable, Sendable { case debug, release }

  /// The options of `build`.
  public struct Build: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// One product to build; every target when nil.
    public var product: String?
    /// One target to build; every target when nil.
    public var target: String?
    public var configuration: Configuration = .debug
    /// Where it is to run, such as `platform=iOS Simulator,name=iPhone 17`;
    /// this computer when nil.
    public var destination: String?
    /// A name `sdkList()` lists, or a `.sdk` path.
    public var sdk: String?

    public init() {}
  }

  /// The options of `run`.
  public struct Run: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// The product to run; the package's only one when nil.
    public var product: String?
    /// The target to run when selecting an executable by target.
    public var target: String?
    /// The arguments the program gets.
    public var arguments: [String] = []
    public var configuration: Configuration = .debug
    /// Where to run it, as for `Build`.
    public var destination: String?
    /// An SDK, as for `Build`.
    public var sdk: String?

    public init() {}
  }

  /// The options of `test`.
  public struct Test: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// One test product; all of them when nil.
    public var product: String?
    /// One test target; all of them when nil.
    public var target: String?
    /// Only the tests matching this regular expression.
    public var filter: String?
    public var configuration: Configuration = .debug
    /// Where to run them, as for `Build`.
    public var destination: String?
    /// An SDK, as for `Build`.
    public var sdk: String?

    public init() {}
  }

  /// The options of `kiosBuild`.
  public struct KiOSBuild: HSRRequest, Equatable {
    /// The KiOS sources, relative to the Work folder; kcode's default when nil.
    public var tree: String?
    /// Where the SDK is written, relative to the Work folder; kcode's default
    /// when nil.
    public var out: String?
    public var configuration: Configuration = .debug

    public init() {}
  }

  /// Builds the package, or one product or target:
  /// `build(HSRKCode.Build().product("x").configuration(.release))`. The
  /// output holds the compiler's errors when it fails.
  public static func build(_ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("build", request, on: machine)
  }

  /// Builds and runs a product with arguments:
  /// `run(HSRKCode.Run().product("tool").arguments(["--help"]))`.
  public static func run(_ request: Run = Run(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("run", request, on: machine)
  }

  /// Runs the package's tests, only those matching the request's `filter`
  /// when given: `test(HSRKCode.Test().filter("ParserTests"))`.
  public static func test(_ request: Test = Test(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("test", request, on: machine)
  }

  /// Builds the KiOS SDK (`kcode kios build`).
  public static func kiosBuild(_ request: KiOSBuild = KiOSBuild(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("kiosBuild", request, on: machine)
  }

  /// The installed SDKs, as JSON (`kcode sdk list --json`).
  public static func sdkList(on machine: String? = nil) throws -> HSRCommandResult {
    try call("sdkList", KiOSBuild(), on: machine)
  }

  /// Checks the kcode setup (`kcode doctor`).
  public static func doctor(on machine: String? = nil) throws -> HSRCommandResult {
    try call("doctor", KiOSBuild(), on: machine)
  }

  private static func call<Request: Encodable>(
    _ operation: String, _ request: Request, on machine: String?
  ) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "kcode", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}
