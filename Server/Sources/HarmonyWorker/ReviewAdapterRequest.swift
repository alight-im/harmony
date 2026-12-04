import Foundation
import HarmonyCore
import Kten

/// The HSR host request that calls a version control adapter's operation
/// (docs/REVIEW.md, Adapters), and the reading of its answer, in the HSR
/// ABI's encoding, Kten.
struct ReviewAdapterRequest: Encodable, Sendable {
  /// The adapter's operations.
  enum Operation: String, Sendable {
    case snapshot = "vcs.snapshot"
    case publish = "vcs.publish"
  }

  var plugin: String
  var component = "plugin"
  var operation: String
  /// The operation's request, Kten as the HSR ABI carries it.
  var payload: Data
  var appID: String

  init(app: String, operation: Operation, request: some Encodable) throws {
    plugin = app
    self.operation = operation.rawValue
    appID = app
    payload = try KtenEncoder().encode(request)
  }

  /// The answer of a finished call: its output is the base64 of the HSR
  /// answer, whose payload is the operation's Kten answer.
  ///
  /// - Throws: ``ReviewRefusal`` with the adapter's error, or with what
  ///   could not be read.
  static func answer<Answer: Decodable>(_ type: Answer.Type, inOutput output: String?) throws -> Answer {
    guard let output, let bytes = Data(base64Encoded: output) else {
      throw ReviewRefusal("The computer answered something that is not an HSR answer: \(output?.prefix(200) ?? "nothing")")
    }
    let answer: HostAnswer
    do { answer = try KtenDecoder().decode(HostAnswer.self, from: bytes) } catch {
      throw ReviewRefusal("The computer's HSR answer could not be read: \(error)")
    }
    if let error = answer.error { throw ReviewRefusal(error) }
    guard let payload = answer.payload else { throw ReviewRefusal("The adapter answered nothing.") }
    do { return try KtenDecoder().decode(Answer.self, from: payload) } catch {
      throw ReviewRefusal("The adapter's answer could not be read as \(Answer.self): \(error)")
    }
  }

  private struct HostAnswer: Decodable {
    var payload: Data?
    var error: String?
  }
}
