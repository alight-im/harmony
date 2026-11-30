#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The Swift Tools App's operations (PLUGIN_ARCHITECTURE.md, Harmony's Apps):
/// each `HSRSwift` call's request turned into `swift` processes, with the
/// request's toolchain and SDK. The App's plugin answers with it, running
/// processes through the host; tests give it a stub.
public struct HSRSwiftToolsOperations: Sendable {
  /// Runs one process in a folder of the Work folder.
  public typealias Run = @Sendable (_ command: HSRSwiftToolchains.Command, _ directory: String) throws -> HSRCommandResult

  let run: Run

  public init(run: @escaping Run) {
    self.run = run
  }

  /// The toolchains, running their processes in the Work folder.
  var toolchains: HSRSwiftToolchains {
    HSRSwiftToolchains { executable, arguments, environment in
      try run(.init(executable: executable, arguments: arguments, environment: environment), ".")
    }
  }

  /// Answers `operation` for its request in `payload`, as JSON.
  public func handle(_ operation: String, payload: Data) throws -> Data {
    let decoder = JSONDecoder()
    switch operation {
    case "resolve", "clean", "describe", "show-dependencies":
      let request = try decoder.decode(HSRPackageRequest.self, from: payload)
      return try encode(try run(.init(executable: "swift", arguments: ["package", operation]), request.package ?? "."))
    case "build":
      let request = try decoder.decode(HSRSwift.Build.self, from: payload)
      var arguments = try common("build", request.configuration, request.triple, request.sdk, request.toolchain)
      if let target = request.target { arguments += ["--target", try HSRToolName.checked(target)] }
      if let product = request.product { arguments += ["--product", try HSRToolName.checked(product)] }
      return try encode(try run(try toolchains.command(arguments, toolchain: request.toolchain), request.package))
    case "run":
      let request = try decoder.decode(HSRSwift.Run.self, from: payload)
      var arguments = try common("run", request.configuration, request.triple, request.sdk, request.toolchain)
      if let product = request.product { arguments.append(try HSRToolName.checked(product)) }
      if !request.arguments.isEmpty { arguments += ["--"] + request.arguments }
      return try encode(try run(try toolchains.command(arguments, toolchain: request.toolchain), request.package))
    case "test":
      let request = try decoder.decode(HSRSwift.Test.self, from: payload)
      var arguments = try common("test", request.configuration, request.triple, request.sdk, request.toolchain)
      if let filter = request.filter { arguments += ["--filter", filter] }
      return try encode(try run(try toolchains.command(arguments, toolchain: request.toolchain), request.package))
    case "toolchains":
      return try JSONEncoder().encode(try toolchains.toolchains())
    case "sdks":
      let request = try decoder.decode(HSRSwiftSDKRequest.self, from: payload)
      return try JSONEncoder().encode(try toolchains.sdks(toolchain: request.toolchain))
    default:
      throw HSRToolError.unsupported(app: "Swift Tools", operation: operation)
    }
  }

  /// `swift <operation>`'s arguments every build, run and test shares.
  func common(
    _ operation: String, _ configuration: HSRSwift.Configuration, _ triple: String?, _ sdk: String?,
    _ toolchain: HSRSwiftToolchain?
  ) throws -> [String] {
    var arguments = [operation, "--configuration", configuration.rawValue]
    if let triple { arguments += ["--triple", try HSRToolName.checked(triple)] }
    if let sdk { arguments += try toolchains.sdkArguments(try HSRToolName.checked(sdk), toolchain: toolchain) }
    return arguments
  }

  private func encode(_ result: HSRCommandResult) throws -> Data {
    try JSONEncoder().encode(result)
  }
}
