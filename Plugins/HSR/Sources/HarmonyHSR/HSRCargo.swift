// In a Work script this file is its own module, `HSRCargo`, imported once
// its tools are loaded (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if HSR_PLUGIN_MODULE
  import HarmonyHSR
#endif

/// Typed Cargo operations, answered by the Cargo Tools App (`cargo-tools`).
/// Each takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on
/// another machine).
public enum HSRCargo {
  public enum Profile: String, Codable, Sendable { case debug, release }

  /// Builds the package, or one binary, for an optional target.
  public static func build(
    package: String = ".", name: String? = nil, triple: String? = nil,
    profile: Profile = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("build", HSRPackageRequest(
      package: package, product: name, triple: triple, configuration: profile.rawValue), on: machine)
  }

  /// Runs the package's tests, only those matching `filter` when given.
  public static func test(
    package: String = ".", name: String? = nil, filter: String? = nil,
    triple: String? = nil, profile: Profile = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("test", HSRPackageRequest(
      package: package, product: name, filter: filter, triple: triple, configuration: profile.rawValue), on: machine)
  }

  /// Builds and runs a binary with arguments.
  public static func run(
    package: String = ".", name: String? = nil, arguments: [String] = [],
    triple: String? = nil, profile: Profile = .debug, on machine: String? = nil
  ) throws -> HSRCommandResult {
    try call("run", HSRPackageRequest(
      package: package, product: name, triple: triple, configuration: profile.rawValue, arguments: arguments),
      on: machine)
  }

  /// Removes the package's build products.
  public static func clean(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("clean", HSRPackageRequest(package: package), on: machine)
  }

  private static func call(_ operation: String, _ request: HSRPackageRequest, on machine: String?) throws -> HSRCommandResult {
    try HSRRemoteCall.call(
      plugin: "cargo-tools", operation: operation, request: request, on: machine, as: HSRCommandResult.self)
  }
}
