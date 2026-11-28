import Foundation
import HSRCloudPlugins
import HarmonyHSR

/// Recorded CLI output (Fixtures/) and a stub host that answers commands
/// with it and remembers what it was asked to run. No network.
final class RecordingHost: @unchecked Sendable {
  /// The commands run, in order.
  private(set) var commands: [CloudCommand] = []
  private let answer: (CloudCommand) throws -> HSRCommandResult

  init(_ answer: @escaping (CloudCommand) throws -> HSRCommandResult) { self.answer = answer }

  func run(_ command: CloudCommand) throws -> HSRCommandResult {
    commands.append(command)
    return try answer(command)
  }
}

enum CloudPluginFixtures {
  /// The text of `Fixtures/<name>`.
  static func text(_ name: String) throws -> String {
    guard let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures") else {
      throw FixtureError.missing(name)
    }
    return try String(contentsOf: url, encoding: .utf8)
  }

  /// A succeeding command whose output is `Fixtures/<name>`.
  static func output(_ name: String) throws -> HSRCommandResult {
    HSRCommandResult(exitCode: 0, output: try text(name))
  }

  /// `request` as the plugin's payload.
  static func payload<Request: Encodable>(_ request: Request) throws -> Data {
    try JSONEncoder().encode(request)
  }

  enum FixtureError: Error { case missing(String) }
}
