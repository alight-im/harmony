// Part of the App's declared script API (PLUGIN_ARCHITECTURE.md, Script
// interfaces): `hsr-package --script-api` extracts the `HSRSwift` module's
// interface from it, and the App's plugin shares its types.

/// Typed SwiftPM operations available to Work scripts, answered by the Swift
/// Tools App (`swift-tools`) when it is enabled on the computer. Each takes
/// an optional `on:` machine (PLUGIN_ARCHITECTURE.md, Calls on another machine).
///
/// A build, run or test takes its options as one request, set in any order
/// (`HSRSwift.Build().product("x").toolchain(.swiftly("6.4.2"))`). It runs
/// the `swift` the person's login `PATH` finds first unless the request
/// names a toolchain; `toolchains()` and `sdks()` list what is installed.
public enum HSRSwift {
  public enum Configuration: String, Codable, Sendable { case debug, release }

  /// The options of `build`.
  public struct Build: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// One target to build; every target when nil.
    public var target: String?
    /// One product to build; every target when nil.
    public var product: String?
    /// The target triple (`--triple`), such as `x86_64-unknown-linux-gnu`.
    public var triple: String?
    /// A Swift SDK to build with (`--swift-sdk`, a name `sdks()` lists, such
    /// as `x86_64-swift-linux-musl`), or an Xcode platform SDK
    /// (`iphonesimulator`, `macosx26.1`) passed as `--sdk` with its path.
    public var sdk: String?
    public var configuration: Configuration = .debug
    /// The toolchain to build with; the login `PATH`'s `swift` when nil.
    public var toolchain: HSRSwiftToolchain?

    public init() {}
  }

  /// The options of `run`.
  public struct Run: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// The executable product to run; the package's only one when nil.
    public var product: String?
    /// The arguments the program gets.
    public var arguments: [String] = []
    /// The target triple (`--triple`).
    public var triple: String?
    /// A Swift SDK (`--swift-sdk`) or an Xcode platform SDK, as for `Build`.
    public var sdk: String?
    public var configuration: Configuration = .debug
    /// The toolchain to build and run with; the login `PATH`'s `swift` when nil.
    public var toolchain: HSRSwiftToolchain?

    public init() {}
  }

  /// The options of `test`.
  public struct Test: HSRRequest, Equatable {
    /// The package's folder, relative to the Work folder.
    public var package: String = "."
    /// Only the tests matching this (`--filter`), such as `ParserTests`.
    public var filter: String?
    /// The target triple (`--triple`).
    public var triple: String?
    /// A Swift SDK (`--swift-sdk`) or an Xcode platform SDK, as for `Build`.
    public var sdk: String?
    public var configuration: Configuration = .debug
    /// The toolchain to test with; the login `PATH`'s `swift` when nil.
    public var toolchain: HSRSwiftToolchain?

    public init() {}
  }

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

  /// Builds the package, or one target or product, with the request's
  /// options in any order: `build(HSRSwift.Build().product("x").sdk("x86_64-swift-linux-musl")
  /// .toolchain(.swiftly("6.4.2")))`. The output holds the compiler's errors
  /// when it fails.
  public static func build(_ request: Build = Build(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("build", request, on: machine)
  }

  /// Builds and runs an executable product with arguments:
  /// `run(HSRSwift.Run().product("tool").arguments(["--help"]))`.
  public static func run(_ request: Run = Run(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("run", request, on: machine)
  }

  /// Runs the package's tests, only those matching the request's `filter`
  /// when given: `test(HSRSwift.Test().filter("ParserTests"))`.
  public static func test(_ request: Test = Test(), on machine: String? = nil) throws -> HSRCommandResult {
    try call("test", request, on: machine)
  }

  /// Every Swift toolchain on the computer: each swiftly installs, each
  /// Xcode's, and the login `PATH`'s `swift` (the default), each with its
  /// `swift --version` and the `toolchain` value that picks it.
  public static func toolchains(on machine: String? = nil) throws -> [HSRSwiftToolchainInfo] {
    try call("toolchains", HSRPackageRequest(), on: machine)
  }

  /// Every SDK a build can name as `sdk`: the Swift SDKs `swift sdk list`
  /// shows for `toolchain` (the default's when nil), and the platform SDKs
  /// of the selected Xcode.
  public static func sdks(toolchain: HSRSwiftToolchain? = nil, on machine: String? = nil) throws -> [HSRSwiftSDKInfo] {
    try call("sdks", HSRSwiftSDKRequest(toolchain: toolchain), on: machine)
  }

  private static func call<Request: Encodable, Answer: Decodable>(
    _ operation: String, _ request: Request, on machine: String?
  ) throws -> Answer {
    try HSRRemoteCall.call(plugin: "swift-tools", operation: operation, request: request, on: machine, as: Answer.self)
  }
}

/// Which Swift toolchain runs a command (Swift Tools, PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps): a swiftly one or an Xcode's, by version.
public enum HSRSwiftToolchain: Codable, Sendable, Equatable, Hashable {
  /// A toolchain swiftly installed, by its version or selector (`"6.4.2"`,
  /// `"main-snapshot"`); swiftly's toolchain in use when empty.
  case swiftly(String = "")
  /// An Xcode's toolchain, by the Xcode's version (`"26.1"`) or app name
  /// (`"Xcode-beta"`); the selected Xcode (`xcode-select -p`) when empty.
  case xcode(String = "")

  private enum CodingKeys: String, CodingKey {
    case swiftly, xcode
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    if let version = try container.decodeIfPresent(String.self, forKey: .swiftly) {
      self = .swiftly(version)
    } else if let version = try container.decodeIfPresent(String.self, forKey: .xcode) {
      self = .xcode(version)
    } else {
      throw DecodingError.dataCorrupted(.init(
        codingPath: decoder.codingPath, debugDescription: "Expected a swiftly or Xcode toolchain."))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
    case .swiftly(let version): try container.encode(version, forKey: .swiftly)
    case .xcode(let version): try container.encode(version, forKey: .xcode)
    }
  }
}

/// One installed Swift toolchain, as `HSRSwift.toolchains()` lists it.
public struct HSRSwiftToolchainInfo: Codable, Sendable, Equatable {
  /// What picks it as a request's `toolchain`; nil for the login `PATH`'s
  /// `swift`, which a request without one uses.
  public var toolchain: HSRSwiftToolchain?
  /// `swiftly 6.4.2`, `Xcode 26.1 (17B55)`, `login PATH`.
  public var name: String
  /// Its folder, or its `swift` executable's path.
  public var location: String
  /// The first line of its `swift --version`.
  public var swiftVersion: String
  /// Whether a call without a toolchain uses it: the login `PATH`'s `swift`,
  /// and the swiftly or Xcode toolchain that one is.
  public var isDefault: Bool

  public init(toolchain: HSRSwiftToolchain?, name: String, location: String, swiftVersion: String, isDefault: Bool) {
    self.toolchain = toolchain
    self.name = name
    self.location = location
    self.swiftVersion = swiftVersion
    self.isDefault = isDefault
  }
}

/// One SDK a build can name as its `sdk`, as `HSRSwift.sdks()` lists it.
public struct HSRSwiftSDKInfo: Codable, Sendable, Equatable {
  public enum Kind: String, Codable, Sendable { case swiftSDK, xcodePlatform }

  /// What a request's `sdk` names: `x86_64-swift-linux-musl`, `iphonesimulator26.1`.
  public var name: String
  /// A Swift SDK (`swift sdk list`, built with `--swift-sdk`) or an Xcode
  /// platform SDK (built with `--sdk` and its path).
  public var kind: Kind
  /// What it is: the Swift SDK bundle's line, or the platform's title.
  public var detail: String

  public init(name: String, kind: Kind, detail: String) {
    self.name = name
    self.kind = kind
    self.detail = detail
  }
}

/// The request of `HSRSwift.sdks`.
public struct HSRSwiftSDKRequest: Codable, Sendable, Equatable {
  public var toolchain: HSRSwiftToolchain?

  public init(toolchain: HSRSwiftToolchain? = nil) {
    self.toolchain = toolchain
  }
}
