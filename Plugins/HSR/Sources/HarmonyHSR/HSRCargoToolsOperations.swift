#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// The Cargo Tools App's operations (PLUGIN_ARCHITECTURE.md, Harmony's Apps):
/// each `HSRCargo` call's request turned into `cargo` processes, through
/// `rustup run <toolchain>` when the request names a toolchain, and the
/// toolchain and target lists. The App's plugin answers with it, running
/// processes through the host; tests give it a stub.
public struct HSRCargoToolsOperations: Sendable {
  /// Runs one process in a folder of the Work folder.
  public typealias Run = @Sendable (_ command: HSRSwiftToolchains.Command, _ directory: String) throws -> HSRCommandResult

  let run: Run

  public init(run: @escaping Run) {
    self.run = run
  }

  /// Answers `operation` for its request in `payload`, as JSON.
  public func handle(_ operation: String, payload: Data) throws -> Data {
    let decoder = JSONDecoder()
    switch operation {
    case "build":
      let request = try decoder.decode(HSRCargo.Build.self, from: payload)
      var arguments = try common("build", request.profile, request.triple)
      if let name = request.name { arguments += ["--bin", try HSRToolName.checked(name)] }
      return try encode(try cargo(arguments, toolchain: request.toolchain, in: request.package))
    case "test":
      let request = try decoder.decode(HSRCargo.Test.self, from: payload)
      var arguments = try common("test", request.profile, request.triple)
      if let name = request.name { arguments += ["--package", try HSRToolName.checked(name)] }
      if let filter = request.filter { arguments += ["--", filter] }
      return try encode(try cargo(arguments, toolchain: request.toolchain, in: request.package))
    case "run":
      let request = try decoder.decode(HSRCargo.Run.self, from: payload)
      var arguments = try common("run", request.profile, request.triple)
      if let name = request.name { arguments += ["--bin", try HSRToolName.checked(name)] }
      if !request.arguments.isEmpty { arguments += ["--"] + request.arguments }
      return try encode(try cargo(arguments, toolchain: request.toolchain, in: request.package))
    case "clean":
      let request = try decoder.decode(HSRPackageRequest.self, from: payload)
      return try encode(try cargo(["clean", "--manifest-path", "Cargo.toml"], toolchain: nil, in: request.package ?? "."))
    case "toolchains":
      return try JSONEncoder().encode(try toolchains())
    case "targets":
      let request = try decoder.decode(HSRPackageRequest.self, from: payload)
      var arguments = ["target", "list", "--installed"]
      if let toolchain = request.toolchain { arguments += ["--toolchain", try HSRToolName.checked(toolchain)] }
      let list = try output(.init(executable: "rustup", arguments: arguments), doing: "listing rustup's targets")
      return try JSONEncoder().encode(Self.lines(list))
    default:
      throw HSRToolError.unsupported(app: "Cargo Tools", operation: operation)
    }
  }

  /// `cargo <operation>`'s arguments every build, run and test shares.
  func common(_ operation: String, _ profile: HSRCargo.Profile, _ triple: String?) throws -> [String] {
    var arguments = [operation, "--manifest-path", "Cargo.toml"]
    if profile == .release { arguments.append("--release") }
    if let triple { arguments += ["--target", try HSRToolName.checked(triple)] }
    return arguments
  }

  /// The process running `cargo arguments` with `toolchain`: `rustup run
  /// <toolchain> cargo …`, or the login `PATH`'s `cargo` when nil.
  static func command(_ arguments: [String], toolchain: String?) throws -> HSRSwiftToolchains.Command {
    guard let toolchain else { return .init(executable: "cargo", arguments: arguments) }
    return .init(executable: "rustup", arguments: ["run", try HSRToolName.checked(toolchain), "cargo"] + arguments)
  }

  private func cargo(_ arguments: [String], toolchain: String?, in directory: String) throws -> HSRCommandResult {
    try run(try Self.command(arguments, toolchain: toolchain), directory)
  }

  /// Every rustup toolchain, the default one marked, each with its `rustc --version`.
  func toolchains() throws -> [HSRCargoToolchain] {
    let list = try output(.init(executable: "rustup", arguments: ["toolchain", "list"]), doing: "listing rustup's toolchains")
    return try Self.toolchains(list).map { name, isDefault in
      let version = try output(
        .init(executable: "rustup", arguments: ["run", name, "rustc", "--version"]), doing: "reading \(name)'s rustc --version")
      return HSRCargoToolchain(name: name, isDefault: isDefault, rustcVersion: Self.lines(version).first ?? version)
    }
  }

  /// The toolchains in `rustup toolchain list`'s output:
  /// `stable-aarch64-apple-darwin (active, default)`.
  static func toolchains(_ output: String) -> [(name: String, isDefault: Bool)] {
    lines(output).compactMap { line in
      guard let name = line.split(separator: " ").first else { return nil }
      let notes = line.dropFirst(name.count)
      return (String(name), notes.contains("default"))
    }
  }

  static func lines(_ output: String) -> [String] {
    output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  private func output(_ command: HSRSwiftToolchains.Command, doing what: String) throws -> String {
    let result = try run(command, ".")
    guard result.succeeded else {
      throw HSRSwiftToolchainError.failed(what, result.exitCode, result.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    return result.output
  }

  private func encode(_ result: HSRCommandResult) throws -> Data {
    try JSONEncoder().encode(result)
  }
}
