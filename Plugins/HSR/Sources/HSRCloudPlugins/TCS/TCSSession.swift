import Foundation
import HarmonyHSR

/// One TCS call's `tcs` processes, against the control plane its request
/// names. Every region is its own control plane: a region name is looked up
/// in `GET v1/system/regions` on the default control plane and the call runs
/// with that region's `TCS_ADDRESS`; the token (identity is global) is the
/// computer's own, which `tcs` reads from its environment or
/// `~/.tcs/config.json`.
struct TCSSession {
  /// The bound on one `tcs` process.
  static let timeoutSeconds: Int64 = 120

  let region: String?
  let run: (CloudCommand) throws -> HSRCommandResult
  private var address: String?
  private var resolved = false

  init(region: String?, run: @escaping (CloudCommand) throws -> HSRCommandResult) {
    self.region = region
    self.run = run
  }

  /// The process environment that points `tcs` at the request's region.
  mutating func environment() throws -> [String: String] {
    if !resolved {
      address = try Self.address(of: region, run: run)
      resolved = true
    }
    return address.map { ["TCS_ADDRESS": $0] } ?? [:]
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
    let regions = try TCSOutput.items(HSRTCSRegion.self, from: try TCSOutput.callBody(output, command: "call GET v1/system/regions"),
                                      command: "call GET v1/system/regions")
    guard let match = regions.first(where: { $0.name == name }) else {
      throw CloudCommandError.unknownRegion(name, known: regions.map(\.name).sorted())
    }
    return match.controlPlane
  }

  /// Runs `tcs arguments` against the region and answers what it printed.
  mutating func output(_ arguments: [String], input: Data? = nil) throws -> String {
    let command = CloudCommand(arguments: arguments, environment: try environment(), input: input, timeoutSeconds: Self.timeoutSeconds)
    return try Self.output(of: command, run: run)
  }

  /// The body `tcs call method path` answers; `body` goes on standard input.
  mutating func call(_ method: String, _ path: String, body: Data? = nil) throws -> String {
    let output = try output(["call", method, path] + (body == nil ? [] : ["-"]), input: body)
    return try TCSOutput.callBody(output, command: "call \(method) \(path)")
  }

  /// `tcs call method path` decoded as `type`.
  mutating func decode<Value: Decodable>(
    _ type: Value.Type, _ method: String, _ path: String, body: [String: Any]? = nil
  ) throws -> Value {
    let text = try call(method, path, body: try body.map { try JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) })
    return try TCSOutput.decode(type, from: text, command: "call \(method) \(path)")
  }

  /// The `items` of the list `tcs call GET path` answers.
  mutating func items<Item: Decodable>(_ type: Item.Type, _ path: String) throws -> [Item] {
    try TCSOutput.items(type, from: try call("GET", path), command: "call GET \(path)")
  }

  private static func output(of command: CloudCommand, run: (CloudCommand) throws -> HSRCommandResult) throws -> String {
    let result = try run(command)
    let summary = command.arguments.joined(separator: " ")
    if result.output.hasPrefix("[Earlier output omitted") { throw CloudCommandError.outputTooLarge(tool: "tcs", command: summary) }
    guard result.succeeded else {
      throw CloudCommandError.failed(tool: "tcs", command: summary, exitCode: result.exitCode, output: result.output)
    }
    return result.output
  }
}
