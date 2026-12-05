#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// One KCode App call that submits to ABS. The script selects the build
/// inputs, never a command, extra compiler arguments or environment.
public struct HSRKCodeOutpost: Sendable {
  /// Login PATH tool declared in KCode's App manifest.
  public let executable: String
  /// Host process arguments, each passed separately.
  public let arguments: [String]
  /// Package directory relative to Work. The host enforces confinement.
  public let directory: String

  /// Decode the same request the App advertises to scripts, even for dry runs.
  public init(operation: String, payload: Data) throws {
    switch operation {
    case "absBuild":
      let request = try HSRWire.decode(HSRKCode.ABSBuild.self, from: payload)
      executable = "kcode"
      directory = try Self.folder(request.package)
      arguments = try Self.build(request)
    case "absTest":
      let request = try HSRWire.decode(HSRKCode.ABSTest.self, from: payload)
      executable = "abs"
      directory = try Self.folder(request.package)
      guard Self.focused(request.filter) else {
        throw HSRToolError.missingArgument("a named ABS suite or test filter")
      }
      arguments = try ["test", Self.peer(request.outpost), ".", "--filter", request.filter]
        + Self.options(jobs: request.jobs, edits: request.edits)
    default:
      throw HSRToolError.unsupported(app: "KCode", operation: operation)
    }
  }

  static func build(_ request: HSRKCode.ABSBuild) throws -> [String] {
    guard request.products.count <= 64, request.products.isEmpty || request.target == nil,
          Set(request.products).count == request.products.count else {
      throw HSRToolError.missingArgument("one target or up to 64 distinct ABS products")
    }
    var arguments = ["build", "--build-system", "abs", "--no-kios",
                     "--configuration", request.configuration == .debug ? "Debug" : "Release"]
    if let peerName = request.outpost { arguments += ["--outpost", try peer(peerName)] }
    if let target = request.target { arguments += ["--target", try name(target)] }
    if !request.products.isEmpty {
      arguments.append(request.products.count == 1 ? "--product" : "--products")
      arguments += try request.products.map(name)
    }
    switch (request.platform, request.swiftSDK, request.runtime) {
    case (nil, nil, nil): break
    case (let platform?, nil, nil):
      arguments += ["--sdk", platform == .ios ? "ios" : "macosx"]
    case (nil, let sdk?, nil):
      arguments += ["--swift-sdk", try sdkID(sdk)]
    case (nil, nil, let digest?):
      arguments += ["--runtime", try runtimeDigest(digest)]
    default:
      throw HSRToolError.missingArgument("only one SDK selection from platform, swiftSDK and runtime")
    }
    if request.dryRun { arguments.append("--dry-run") }
    return arguments + (try options(jobs: request.jobs, edits: request.edits))
  }

  static func sdkID(_ sdk: String) throws -> String {
    guard sdk.utf8.count <= 128, let first = sdk.utf8.first, alphanumeric(first),
          sdk.utf8.allSatisfy({ alphanumeric($0) || "+-._".utf8.contains($0) }) else {
      throw HSRToolError.missingArgument("a Swift SDK identifier")
    }
    return sdk
  }

  static func runtimeDigest(_ digest: String) throws -> String {
    guard digest.utf8.count == 64, digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
      throw HSRToolError.missingArgument("a lowercase SHA-256 digest for the uploaded ABS runtime")
    }
    return digest
  }

  private static func alphanumeric(_ value: UInt8) -> Bool {
    (48...57).contains(value) || (65...90).contains(value) || (97...122).contains(value)
  }

  /// ABS accepts names with spaces, accents and plus signs as single arguments.
  static func name(_ value: String) throws -> String {
    guard value.utf8.count <= 255, let first = value.first, !value.hasSuffix(" "),
          first.isLetter || first.isNumber || first == "_",
          value.allSatisfy({ $0.isLetter || $0.isNumber || "_.+ -".contains($0) }) else {
      throw HSRToolError.missingArgument("a product or target name without options or paths")
    }
    return value
  }

  /// Preserve ABS's focused suite restrictions without linking a regex runtime into Wasm.
  static func focused(_ filter: String) -> Bool {
    guard filter.utf8.count <= 1024 else { return false }
    let names = filter.split(separator: "|", omittingEmptySubsequences: false)
    return (1...32).contains(names.count) && names.allSatisfy { name in
      let parts = name.split(separator: "/", omittingEmptySubsequences: false)
      return name.utf8.count <= 255 && (1...2).contains(parts.count) && parts.allSatisfy { part in
        guard let first = part.utf8.first, !(48...57).contains(first) else { return false }
        return part.utf8.allSatisfy { alphanumeric($0) || $0 == 95 }
      }
    }
  }

  static func options(jobs: Int?, edits: HSRKCode.Edits) throws -> [String] {
    var flags = [String]()
    if let jobs {
      guard (1...4).contains(jobs) else { throw HSRToolError.missingArgument("one to four parallel compiler jobs") }
      flags += ["--jobs", String(jobs)]
    }
    switch edits {
    case .none: break
    case .package: flags.append("--include-edits")
    case .graph: flags.append("--include-graph-edits")
    }
    return flags
  }

  static func peer(_ name: String) throws -> String {
    guard name.utf8.count <= 253, name.hasSuffix(".mesh"), name.count > 5,
          name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
            (1...63).contains(label.utf8.count) && !label.hasPrefix("-") && !label.hasSuffix("-") &&
              label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
          }) else { throw HSRToolError.missingArgument("a trusted MeshScale outpost name ending in .mesh") }
    return name
  }

  static func folder(_ path: String) throws -> String {
    guard !path.isEmpty, path.utf8.count <= 4096, !path.hasPrefix("/"), !path.hasPrefix("~"), !path.hasPrefix("-"),
          !path.contains("\\"), !path.contains(":"), path.utf8.allSatisfy({ $0 >= 32 && $0 != 127 }),
          !path.split(separator: "/").contains("..")
    else { throw HSRToolError.pathOutsideWork(path) }
    return path
  }
}
