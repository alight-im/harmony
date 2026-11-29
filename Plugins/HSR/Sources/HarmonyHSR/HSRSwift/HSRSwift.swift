// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRSwift` module's
// interface from it, and the App's plugin shares its types.

/// Typed SwiftPM operations available to Work scripts, answered by the Swift
/// Tools App (`swift-tools`) when it is enabled on the computer. Each takes
/// an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another machine).
public enum HSRSwift {
  public enum Configuration: String, Codable, Sendable { case debug, release }

  /// Resolves the package's dependencies.
  public static func resolve(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("resolve", HSRPackageRequest(package: package), on: machine)
  }

  /// Removes the package's build products.
  public static func clean(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("clean", HSRPackageRequest(package: package), on: machine)
  }

  /// Describes the package: its products, targets and their sources.
  public static func describe(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("describe", HSRPackageRequest(package: package), on: machine)
  }

  /// Lists the package's dependencies as a tree.
  public static func showDependencies(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("show-dependencies", HSRPackageRequest(package: package), on: machine)
  }

  /// Builds the package, or one target, for an optional triple; the output
  /// holds the compiler's errors when it fails.
  public static func build(
    package: String = ".", target: String? = nil, triple: String? = nil,
    configuration: Configuration = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("build", HSRPackageRequest(
      package: package, target: target, triple: triple, configuration: configuration.rawValue), on: machine)
  }

  /// Builds and runs an executable product with arguments.
  public static func run(
    package: String = ".", product: String? = nil, arguments: [String] = [],
    triple: String? = nil, configuration: Configuration = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("run", HSRPackageRequest(
      package: package, product: product, triple: triple, configuration: configuration.rawValue,
      arguments: arguments), on: machine)
  }

  /// Runs the package's tests, only those matching `filter` when given.
  public static func test(
    package: String = ".", filter: String? = nil, triple: String? = nil,
    configuration: Configuration = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("test", HSRPackageRequest(
      package: package, filter: filter, triple: triple, configuration: configuration.rawValue), on: machine)
  }

  private static func call(_ operation: String, _ request: HSRPackageRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "swift-tools", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}
