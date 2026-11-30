// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRKcode` module's
// interface from it, and the App's plugin shares its request's shape.

/// Typed `kcode` operations, answered by the KCode App (`kcode`). Each takes
/// an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another
/// machine). The machine needs `kcode` on PATH.
public enum HSRKcode {
  public enum Configuration: String, Codable, Sendable { case debug, release }

  /// Builds the package, or one product or target, for an optional
  /// destination (`platform=iOS Simulator,name=iPhone 17`) and SDK (a name
  /// from `sdkList` or a `.sdk` path).
  public static func build(
    package: String = ".", product: String? = nil, target: String? = nil,
    configuration: Configuration = .debug, destination: String? = nil, sdk: String? = nil,
    on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("build", KcodeRequest(
      package: package, product: product, target: target, configuration: configuration.rawValue,
      destination: destination, sdk: sdk), on: machine)
  }

  /// Runs the package's tests, only those matching the regular expression
  /// `filter` when given.
  public static func test(
    package: String = ".", product: String? = nil, target: String? = nil, filter: String? = nil,
    configuration: Configuration = .debug, destination: String? = nil, sdk: String? = nil,
    on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("test", KcodeRequest(
      package: package, product: product, target: target, configuration: configuration.rawValue,
      destination: destination, sdk: sdk, filter: filter), on: machine)
  }

  /// Builds and runs a product with arguments.
  public static func run(
    package: String = ".", product: String? = nil, target: String? = nil, arguments: [String] = [],
    configuration: Configuration = .debug, destination: String? = nil, sdk: String? = nil,
    on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("run", KcodeRequest(
      package: package, product: product, target: target, configuration: configuration.rawValue,
      destination: destination, sdk: sdk, arguments: arguments), on: machine)
  }

  /// Builds the KiOS SDK (`kcode kios build`) from `tree` into `out`, both
  /// relative to the Work folder; kcode's defaults when nil.
  public static func kiosBuild(
    tree: String? = nil, out: String? = nil, configuration: Configuration = .debug,
    on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("kiosBuild", KcodeRequest(configuration: configuration.rawValue, tree: tree, out: out), on: machine)
  }

  /// The installed SDKs, as JSON (`kcode sdk list --json`).
  public static func sdkList(on machine: String? = nil) throws -> HSRCommandResult {
    try call("sdkList", KcodeRequest(), on: machine)
  }

  /// Checks the kcode setup (`kcode doctor`).
  public static func doctor(on machine: String? = nil) throws -> HSRCommandResult {
    try call("doctor", KcodeRequest(), on: machine)
  }

  private static func call(_ operation: String, _ request: KcodeRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(plugin: "kcode", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}

/// What a KCode call sends its plugin; `KCodeHSR` decodes the same shape.
struct KcodeRequest: Codable, Sendable {
  var package: String?
  var product: String?
  var target: String?
  var configuration: String?
  var destination: String?
  var sdk: String?
  var filter: String?
  var arguments: [String]?
  var tree: String?
  var out: String?
}
