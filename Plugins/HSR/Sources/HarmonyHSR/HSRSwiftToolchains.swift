#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Finds and runs Swift toolchains (Swift Tools, PLUGIN_ARCHITECTURE.md,
/// Harmony's Apps): swiftly's, each Xcode's and the login `PATH`'s `swift`.
/// The Swift Tools plugin runs its processes through the host and the
/// script compiler runs them itself, so both choose a toolchain the same
/// way: what swiftly and Xcode report, never a folder written down here.
///
/// - The default, a request without a toolchain, is the `swift` the
///   person's login `PATH` finds first (HSRLoginEnvironment).
/// - `.swiftly(version)` runs `swiftly run swift … +version`, and its
///   folder is the `location` `swiftly list --format json` reports.
/// - `.xcode(version)` runs `xcrun swift …` with `DEVELOPER_DIR` set to the
///   Xcode whose bundle version or app name matches, found through
///   Spotlight (`mdfind`), or `xcode-select -p`'s when the version is empty.
public struct HSRSwiftToolchains: Sendable {
  /// Runs `executable` (a name the host finds on the login `PATH`) with
  /// `arguments` and variables added to its environment.
  public typealias Run = @Sendable (_ executable: String, _ arguments: [String], _ environment: [String: String]) throws
    -> HSRCommandResult

  /// One process: the program's name, its arguments and environment additions.
  public struct Command: Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    public var environment: [String: String]

    public init(executable: String, arguments: [String], environment: [String: String] = [:]) {
      self.executable = executable
      self.arguments = arguments
      self.environment = environment
    }
  }

  /// One toolchain `swiftly list --format json` reports.
  public struct SwiftlyToolchain: Sendable, Equatable {
    /// Its version's name: `6.4.2`, `main-snapshot-2026-11-01`, `xcode`.
    public var name: String
    /// Its folder, holding `usr/bin/swift`.
    public var location: String
    public var isInUse: Bool
    /// Xcode's toolchain as swiftly sees it, which `.xcode` covers.
    public var isSystem: Bool
  }

  /// One installed Xcode.
  public struct Xcode: Sendable, Equatable {
    /// The app's folder: `…/Xcode-beta.app`.
    public var path: String
    /// `26.1`, from the Xcode app's bundle metadata.
    public var version: String
    /// The Xcode app's bundle build version.
    public var build: String
    /// Its developer folder, what `DEVELOPER_DIR` names.
    public var developerDirectory: String { path + "/Contents/Developer" }
    /// The app's name without `.app`: `Xcode-beta`.
    public var appName: String {
      let last = path.split(separator: "/").last.map(String.init) ?? path
      return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }
  }

  let run: Run

  public init(run: @escaping Run) {
    self.run = run
  }

  // MARK: - Running

  /// The process that runs `swift arguments` with `toolchain`; the login
  /// `PATH`'s `swift` when nil.
  ///
  /// - Throws: ``HSRSwiftToolchainError`` when the Xcode it names is not installed.
  public func command(_ arguments: [String], toolchain: HSRSwiftToolchain?) throws -> Command {
    switch toolchain {
    case nil:
      return Command(executable: "swift", arguments: arguments)
    case .swiftly(let version):
      // swiftly reads an argument starting with `+` as its selector; one the
      // command needs is written `++`.
      let escaped = arguments.map { $0.hasPrefix("+") ? "+" + $0 : $0 }
      let selector = version.isEmpty ? [] : ["+" + (try HSRToolName.checked(version))]
      return Command(executable: "swiftly", arguments: ["run", "swift"] + escaped + selector)
    case .xcode(let version):
      return Command(
        executable: "xcrun", arguments: ["swift"] + arguments,
        environment: ["DEVELOPER_DIR": try developerDirectory(version)])
    }
  }

  /// The path of `toolchain`'s `swift` executable, for a program that runs
  /// it itself (the script compiler); the login `PATH`'s when nil.
  public func swiftExecutable(_ toolchain: HSRSwiftToolchain?) throws -> String {
    switch toolchain {
    case nil:
      return try output("which", ["swift"], doing: "finding swift on the login PATH")
    case .swiftly(let version):
      let installed = try swiftlyToolchains()
      guard let match = Self.swiftly(version, in: installed) else {
        throw HSRSwiftToolchainError.swiftlyToolchainMissing(version, installed.map(\.name))
      }
      return match.location + "/usr/bin/swift"
    case .xcode(let version):
      let directory = try developerDirectory(version)
      return try output("xcrun", ["--find", "swift"], environment: ["DEVELOPER_DIR": directory], doing: "finding Xcode's swift")
    }
  }

  // MARK: - Listing

  /// Every toolchain: the login `PATH`'s `swift` first, then swiftly's, then
  /// each Xcode's, each with the first line of its `swift --version`. A
  /// kind that cannot be listed here (no swiftly, no Xcode) is left out.
  public func toolchains() throws -> [HSRSwiftToolchainInfo] {
    let defaultPath = try swiftExecutable(nil)
    let defaultVersion = try version(of: nil)
    var all = [HSRSwiftToolchainInfo(
      toolchain: nil, name: "login PATH", location: defaultPath, swiftVersion: defaultVersion, isDefault: true)]
    for toolchain in try swiftlyToolchains() where !toolchain.isSystem {
      let version = try version(of: .swiftly(toolchain.name))
      all.append(.init(
        toolchain: .swiftly(toolchain.name), name: "swiftly \(toolchain.name)" + (toolchain.isInUse ? " (in use)" : ""),
        location: toolchain.location, swiftVersion: version, isDefault: version == defaultVersion && toolchain.isInUse))
    }
    for xcode in try xcodes() {
      let version = try self.version(of: .xcode(xcode.path))
      all.append(.init(
        toolchain: .xcode(xcode.version), name: "Xcode \(xcode.version) (\(xcode.build))", location: xcode.path,
        swiftVersion: version, isDefault: version == defaultVersion && defaultPath.hasPrefix(xcode.path)))
    }
    return all
  }

  /// The SDKs a build can name: `swift sdk list` with `toolchain`, then the
  /// selected Xcode's platform SDKs (none where there is no Xcode).
  public func sdks(toolchain: HSRSwiftToolchain?) throws -> [HSRSwiftSDKInfo] {
    let list = try command(["sdk", "list"], toolchain: toolchain)
    let swiftSDKs = try output(list.executable, list.arguments, environment: list.environment, doing: "listing Swift SDKs")
    var all = Self.swiftSDKs(swiftSDKs)
    if try isAvailable("xcode-select") {
      let directory: String
      if case .xcode(let version) = toolchain {
        directory = try developerDirectory(version)
      } else {
        directory = try output("xcode-select", ["-p"], doing: "finding the selected developer directory")
      }
      all += try platformSDKs(in: directory)
    }
    return all
  }

  /// The `swift` arguments that build for `sdk`: `--swift-sdk name` for a
  /// Swift SDK, `--sdk <path>` for an Xcode platform SDK (`iphoneos`,
  /// `macosx26.1`), whose path `xcrun --show-sdk-path` gives.
  public func sdkArguments(_ sdk: String, toolchain: HSRSwiftToolchain?) throws -> [String] {
    guard Self.isXcodePlatform(sdk) else { return ["--swift-sdk", sdk] }
    var environment: [String: String] = [:]
    if case .xcode(let version) = toolchain { environment["DEVELOPER_DIR"] = try developerDirectory(version) }
    let path = try output("xcrun", ["--sdk", sdk, "--show-sdk-path"], environment: environment, doing: "finding the \(sdk) SDK")
    return ["--sdk", path]
  }

  // MARK: - swift.org's toolchain for Xcode

  /// The `swift` of the swift.org toolchain installed beside Xcode (the
  /// `.xctoolchain` swift.org's macOS installer puts in the person's or the
  /// system's `Library/Developer/Toolchains`), with the first line of its
  /// `swift --version`; nil where there is no Xcode or no such toolchain.
  ///
  /// xcrun finds it by the alias every swift.org toolchain declares,
  /// `swift`, as `xcrun --toolchain swift` does in a terminal; no folder is
  /// written down here. It is on no `PATH`, so neither a launch agent nor a
  /// login shell finds it as `swift`.
  public func swiftOrgSwift() throws -> (executable: String, version: String)? {
    guard try isAvailable("xcrun") else { return nil }
    let found = try run("xcrun", ["--toolchain", "swift", "--find", "swift"], [:])
    guard found.succeeded else { return nil }
    let executable = found.output.trimmingCharacters(in: .whitespacesAndNewlines)
    // Without such a toolchain, xcrun answers with Xcode's own `swift`.
    let xcodeSwift = try run("xcrun", ["--find", "swift"], [:])
    guard !executable.isEmpty,
      !xcodeSwift.succeeded || xcodeSwift.output.trimmingCharacters(in: .whitespacesAndNewlines) != executable
    else { return nil }
    let version = try output(
      "xcrun", ["--toolchain", "swift", "swift", "--version"], doing: "reading the swift.org toolchain's swift --version")
    return (executable, version.split(whereSeparator: \.isNewline).first.map(String.init) ?? version)
  }

  // MARK: - swiftly

  /// swiftly's installed toolchains; none when swiftly is not installed.
  public func swiftlyToolchains() throws -> [SwiftlyToolchain] {
    guard try isAvailable("swiftly") else { return [] }
    let json = try output("swiftly", ["list", "--format", "json"], doing: "listing swiftly's toolchains")
    return try Self.swiftlyToolchains(json)
  }

  /// The toolchains in `swiftly list --format json`'s output.
  public static func swiftlyToolchains(_ json: String) throws -> [SwiftlyToolchain] {
    struct List: Decodable {
      struct Entry: Decodable {
        struct Version: Decodable {
          var name: String
          var type: String
        }
        var inUse: Bool
        var location: String
        var version: Version
      }
      var toolchains: [Entry]
    }
    let list = try JSONDecoder().decode(List.self, from: Data(json.utf8))
    return list.toolchains.map {
      SwiftlyToolchain(name: $0.version.name, location: $0.location, isInUse: $0.inUse, isSystem: $0.version.type == "system")
    }
  }

  /// The toolchain `version` names among `installed`: its exact name, or
  /// the one in use when empty.
  static func swiftly(_ version: String, in installed: [SwiftlyToolchain]) -> SwiftlyToolchain? {
    let candidates = installed.filter { !$0.isSystem }
    if version.isEmpty { return candidates.first(where: \.isInUse) }
    return candidates.first { $0.name == version } ?? candidates.first { $0.name.hasPrefix(version + "-") }
  }

  // MARK: - Xcode

  /// Every installed Xcode, through Spotlight; none where there is no
  /// `mdfind` (Linux) or no Xcode.
  public func xcodes() throws -> [Xcode] {
    guard try isAvailable("mdfind") else { return [] }
    let paths = try output("mdfind", ["kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'"], doing: "finding Xcode")
    var xcodes: [Xcode] = []
    for path in paths.split(whereSeparator: \.isNewline).map(String.init).sorted() where path.hasSuffix(".app") {
      let info = path + "/Contents/Info"
      let version = try output("defaults", ["read", info, "CFBundleShortVersionString"], doing: "reading Xcode's version")
      let build = try output("defaults", ["read", info, "CFBundleVersion"], doing: "reading Xcode's build version")
      xcodes.append(Xcode(path: path, version: version, build: build))
    }
    return xcodes
  }

  /// The developer folder of the Xcode `version` names: by version, app
  /// name or path; the selected one (`xcode-select -p`) when empty.
  func developerDirectory(_ version: String) throws -> String {
    if version.isEmpty { return try output("xcode-select", ["-p"], doing: "finding the selected Xcode") }
    let installed = try xcodes()
    let match = installed.first { $0.version == version || $0.appName == version || $0.path == version }
      ?? installed.first { $0.version.hasPrefix(version + ".") }
    guard let match else {
      throw HSRSwiftToolchainError.xcodeMissing(version, installed.map { "\($0.version) (\($0.appName))" })
    }
    return match.developerDirectory
  }

  // MARK: - SDK lists

  /// The SDK names in `swift sdk list`'s output: one per line.
  static func swiftSDKs(_ output: String) -> [HSRSwiftSDKInfo] {
    output.split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && !$0.contains(" ") }
      .map { HSRSwiftSDKInfo(name: $0, kind: .swiftSDK, detail: "Swift SDK") }
  }

  /// Lists SDK bundles in the selected developer directory. Xcode has one
  /// SDKs folder per platform; Command Line Tools has one directly in it.
  func platformSDKs(in directory: String) throws -> [HSRSwiftSDKInfo] {
    func entries(_ path: String) throws -> [String] {
      try output("ls", ["-1", path], doing: "listing SDKs in \(path)")
        .split(whereSeparator: \.isNewline).map(String.init)
    }
    let root = try entries(directory)
    var folders: [String] = []
    if root.contains("SDKs") { folders.append(directory + "/SDKs") }
    if root.contains("Platforms") {
      let platforms = directory + "/Platforms"
      for platform in try entries(platforms) where platform.hasSuffix(".platform") {
        let developer = platforms + "/" + platform + "/Developer"
        if try entries(developer).contains("SDKs") { folders.append(developer + "/SDKs") }
      }
    }
    var names: Set<String> = []
    for folder in folders {
      for entry in try entries(folder) where entry.hasSuffix(".sdk") {
        let name = String(entry.dropLast(4)).lowercased()
        if Self.isXcodePlatform(name) { names.insert(name) }
      }
    }
    return names.sorted().map { .init(name: $0, kind: .xcodePlatform, detail: "Apple platform SDK") }
  }

  /// Whether `sdk` names an Xcode platform SDK rather than a Swift SDK.
  static func isXcodePlatform(_ sdk: String) -> Bool {
    let platforms = [
      "macosx", "iphoneos", "iphonesimulator", "appletvos", "appletvsimulator", "watchos", "watchsimulator", "xros",
      "xrsimulator", "driverkit",
    ]
    return platforms.contains { platform in
      sdk == platform || (sdk.hasPrefix(platform) && sdk.dropFirst(platform.count).allSatisfy { $0.isNumber || $0 == "." })
    }
  }

  // MARK: - Processes

  /// The first line of `swift --version` with `toolchain`.
  func version(of toolchain: HSRSwiftToolchain?) throws -> String {
    let command: Command
    if case .xcode(let path) = toolchain, path.hasSuffix(".app") {
      command = Command(executable: "xcrun", arguments: ["swift", "--version"], environment: ["DEVELOPER_DIR": path + "/Contents/Developer"])
    } else {
      command = try self.command(["--version"], toolchain: toolchain)
    }
    let text = try output(command.executable, command.arguments, environment: command.environment, doing: "reading swift --version")
    return text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
  }

  /// Whether the login `PATH` has `executable`.
  func isAvailable(_ executable: String) throws -> Bool {
    try run("which", [executable], [:]).succeeded
  }

  /// What `executable` printed, trimmed.
  ///
  /// - Throws: ``HSRSwiftToolchainError/failed(_:_:_:)`` with its output when it fails.
  func output(_ executable: String, _ arguments: [String], environment: [String: String] = [:], doing what: String)
    throws -> String
  {
    let result = try run(executable, arguments, environment)
    guard result.succeeded else {
      throw HSRSwiftToolchainError.failed(what, result.exitCode, result.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}

/// Why a toolchain could not be found or listed.
public enum HSRSwiftToolchainError: Error, Equatable, Sendable, CustomStringConvertible {
  case swiftlyToolchainMissing(String, [String])
  case xcodeMissing(String, [String])
  case failed(String, Int32, String)

  public var description: String {
    switch self {
    case .swiftlyToolchainMissing(let version, let installed):
      "swiftly has no toolchain \(version.isEmpty ? "in use" : version); installed: "
        + (installed.isEmpty ? "none (or swiftly is not installed)" : installed.joined(separator: ", "))
        + ". Install it with `swiftly install \(version.isEmpty ? "<version>" : version)`."
    case .xcodeMissing(let version, let installed):
      "No Xcode \(version) is installed; installed: " + (installed.isEmpty ? "none" : installed.joined(separator: ", ")) + "."
    case .failed(let what, let status, let output):
      "Failed \(what) (exit \(status)): \(output)"
    }
  }
}
