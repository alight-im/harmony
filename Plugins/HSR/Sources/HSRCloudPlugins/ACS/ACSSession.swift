import Foundation
import HarmonyHSR

/// One ACS call's `acs` processes, against the control plane its request
/// names. Every region is its own control plane: a region name is looked up
/// in `GET v1/system/regions` on the default control plane and the call runs
/// with that region's `ACS_ADDRESS`; the token (identity is global) is the
/// computer's own, which `acs` reads from its environment or
/// `~/.acs/config.json`.
struct ACSSession {
  /// The bound on one `acs` process.
  static let timeoutSeconds: Int64 = 120

  let region: String?
  let run: (CloudCommand) throws -> HSRCommandResult
  private var address: String?
  private var resolved = false

  init(region: String?, run: @escaping (CloudCommand) throws -> HSRCommandResult) {
    self.region = region
    self.run = run
  }

  /// The process environment that points `acs` at the request's region.
  mutating func environment() throws -> [String: String] {
    if !resolved {
      address = try Self.address(of: region, run: run)
      resolved = true
    }
    return address.map { [HSRACSCommandLine.addressVariable: $0] } ?? [:]
  }

  /// The control plane URL of `region`: itself when it is a URL, nil for
  /// the default control plane.
  static func address(
    of region: String?, run: (CloudCommand) throws -> HSRCommandResult
  ) throws -> String? {
    guard let region, !region.isEmpty else { return nil }
    if region.hasPrefix("https://") || region.hasPrefix("http://") {
      return try CloudArgument.plain(region, "region")
    }
    let name = try CloudArgument.name(region, "region")
    let output = try output(of: CloudCommand(arguments: ["call", "GET", "v1/system/regions"], timeoutSeconds: timeoutSeconds), run: run)
    let regions = try ACSOutput.items(HSRACSRegion.self, from: try ACSOutput.callBody(output, command: "call GET v1/system/regions"),
                                      command: "call GET v1/system/regions")
    guard let match = regions.first(where: { $0.name == name }) else {
      throw CloudCommandError.unknownRegion(name, known: regions.map(\.name).sorted())
    }
    return match.controlPlane
  }

  /// Runs `acs arguments` against the region and answers what it printed.
  mutating func output(_ arguments: [String], input: Data? = nil) throws -> String {
    let command = CloudCommand(arguments: arguments, environment: try environment(), input: input, timeoutSeconds: Self.timeoutSeconds)
    return try Self.output(of: command, run: run)
  }

  /// The body `acs call method path` answers; `body` goes on standard input.
  mutating func call(_ method: String, _ path: String, body: Data? = nil) throws -> String {
    let output = try output(["call", method, path] + (body == nil ? [] : ["-"]), input: body)
    return try ACSOutput.callBody(output, command: "call \(method) \(path)")
  }

  /// `acs call method path` decoded as `type`.
  mutating func decode<Value: Decodable>(
    _ type: Value.Type, _ method: String, _ path: String, body: [String: Any]? = nil
  ) throws -> Value {
    let text = try call(method, path, body: try body.map { try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) })
    return try ACSOutput.decode(type, from: text, command: "call \(method) \(path)")
  }

  /// The `items` of the list `acs call GET path` answers.
  mutating func items<Item: Decodable>(_ type: Item.Type, _ path: String) throws -> [Item] {
    try ACSOutput.items(type, from: try call("GET", path), command: "call GET \(path)")
  }

  private static func output(of command: CloudCommand, run: (CloudCommand) throws -> HSRCommandResult) throws -> String {
    let result = try run(command)
    let summary = command.arguments.joined(separator: " ")
    if result.output.hasPrefix("[Earlier output omitted") { throw CloudCommandError.outputTooLarge(tool: HSRACSCommandLine.executable, command: summary) }
    guard result.succeeded else {
      throw CloudCommandError.failed(tool: HSRACSCommandLine.executable, command: summary, exitCode: result.exitCode, output: result.output)
    }
    return result.output
  }
}
