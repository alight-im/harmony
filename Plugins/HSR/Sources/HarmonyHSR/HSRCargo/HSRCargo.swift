// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRCargo` module's
// interface from it, and the App's plugin shares its types.

/// Typed Cargo operations, answered by the Cargo Tools App (`cargo-tools`).
/// Each takes an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on
/// another machine).
///
/// A build, run or test takes its options as one request, set in any order
/// (`HSRCargo.Build().name("indexer").profile(.release).toolchain("nightly")`).
/// It runs the `cargo` the person's login `PATH` finds first unless the
/// request names a rustup toolchain; `toolchains()` and `targets()` list what
/// is installed.
public enum HSRCargo {
  public enum Profile: String, Codable, Sendable { case debug, release }

  /// The options of `build`.
  public struct Build: HSRRequest, Equatable {
    /// The crate's folder, relative to the Work folder.
    public var package: String = "."
    /// One binary to build (`--bin`); every target when nil.
    public var name: String?
    /// The target triple (`--target`), such as `x86_64-unknown-linux-musl`.
    public var triple: String?
    public var profile: Profile = .debug
    /// A rustup toolchain (`stable`, `nightly`, `1.83.0`), run with `rustup
    /// run`; the login `PATH`'s `cargo` when nil.
    public var toolchain: String?

    public init() {}

    enum CodingKeys: String, CodingKey {
      case package, name = "product", triple, profile = "configuration", toolchain
    }
  }

  /// The options of `run`.
  public struct Run: HSRRequest, Equatable {
    /// The crate's folder, relative to the Work folder.
    public var package: String = "."
    /// The binary to run (`--bin`); the crate's only one when nil.
    public var name: String?
    /// The arguments the program gets.
    public var arguments: [String] = []
    /// The target triple (`--target`).
    public var triple: String?
    public var profile: Profile = .debug
    /// A rustup toolchain, run with `rustup run`; the login `PATH`'s `cargo` when nil.
    public var toolchain: String?

    public init() {}

    enum CodingKeys: String, CodingKey {
      case package, name = "product", arguments, triple, profile = "configuration", toolchain
    }
  }

  /// The options of `test`.
  public struct Test: HSRRequest, Equatable {
    /// The crate's folder, relative to the Work folder.
    public var package: String = "."
    /// One package of the workspace to test (`--package`); every one when nil.
    public var name: String?
    /// Only the tests whose names contain this.
    public var filter: String?
    /// The target triple (`--target`).
    public var triple: String?
    public var profile: Profile = .debug
    /// A rustup toolchain, run with `rustup run`; the login `PATH`'s `cargo` when nil.
    public var toolchain: String?

    public init() {}

    enum CodingKeys: String, CodingKey {
      case package, name = "product", filter, triple, profile = "configuration", toolchain
    }
  }

  /// Builds the crate, or one binary, with the request's options in any
  /// order: `build(HSRCargo.Build().name("indexer").triple("x86_64-unknown-linux-musl"))`.
  /// The output holds the compiler's errors when it fails.
  public static func build(_ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("build", request, on: machine)
  }

  /// Runs the crate's tests, only those matching the request's `filter`
  /// when given: `test(HSRCargo.Test().filter("parser"))`.
  public static func test(_ request: Test = Test(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("test", request, on: machine)
  }

  /// Builds and runs a binary with arguments:
  /// `run(HSRCargo.Run().name("tool").arguments(["--help"]))`.
  public static func run(_ request: Run = Run(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("run", request, on: machine)
  }

  /// Removes the package's build products.
  public static func clean(package: String = ".", on machine: String? = nil) throws -> HSRCommandResult {
    try call("clean", HSRPackageRequest(package: package), on: machine)
  }

  /// The rustup toolchains installed on the computer (`rustup toolchain
  /// list`), each with its `rustc --version`: a request's `toolchain` names one.
  public static func toolchains(on machine: String? = nil) throws -> [HSRCargoToolchain] {
    try call("toolchains", HSRPackageRequest(), on: machine)
  }

  /// The targets `toolchain` (the default when nil) can build for (`rustup
  /// target list --installed`): a request's `triple` names one.
  public static func targets(toolchain: String? = nil, on machine: String? = nil) throws -> [String] {
    try call("targets", HSRPackageRequest(toolchain: toolchain), on: machine)
  }

  private static func call<Request: Encodable, Answer: Decodable>(
    _ operation: String, _ request: Request, on machine: String?
  ) throws -> Answer {
    try HSRRemoteCall.call(plugin: "cargo-tools", operation: operation, request: request, on: machine, as: Answer.self)
  }
}

/// One rustup toolchain, as `HSRCargo.toolchains()` lists it.
public struct HSRCargoToolchain: Codable, Sendable, Equatable {
  /// What a request's `toolchain` names: `stable-aarch64-apple-darwin`.
  public var name: String
  /// Whether a call without a toolchain uses it.
  public var isDefault: Bool
  /// The first line of its `rustc --version`.
  public var rustcVersion: String

  public init(name: String, isDefault: Bool, rustcVersion: String) {
    self.name = name
    self.isDefault = isDefault
    self.rustcVersion = rustcVersion
  }
}
