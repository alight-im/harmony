import Foundation
import HarmonyCore
import Kten
import Logging

extension HarmonyConnection {
  /// Presses a button of a list a script showed, and returns once its
  /// computer has done what it does. When the wait ends without an answer the
  /// call is cancelled, so it does not run later.
  ///
  /// - Throws: ``ShownActionFailure`` with what the App answered or how the
  ///   command failed, or the server's refusal, such as for a computer which
  ///   is offline.
  public func press(_ press: ShownActionPress) async throws {
    try await self.press(press, within: .seconds(TunnelCallInput.defaultTimeout + 60))
  }

  func press(_ press: ShownActionPress, within: Duration) async throws {
    try await queuePress(press)
    let bytes: Data
    do {
      bytes = try await hostAnswer(to: press.call, on: "The computer", within: within)
    } catch {
      Self.pressLogger.warning("no answer to a button", metadata: ["call": "\(press.call)", "error": "\(error)"])
      do {
        try await stopTunnelJob(TunnelJobStop(call: press.call, at: Self.millisecondsNow()))
      } catch let stopping {
        // The server still refuses it once it has waited too long.
        Self.pressLogger.warning(
          "a button's call was not cancelled", metadata: ["call": "\(press.call)", "error": "\(stopping)"])
      }
      throw error
    }
    if let failure = try ShownActionFailure(answer: bytes) { throw failure }
  }

  private static let pressLogger = Logger(label: "harmony.shown-actions")
}

/// Why a button's call did not work.
public enum ShownActionFailure: LocalizedError, Equatable {
  /// The App refused or could not do it, in its own words.
  case refused(String)
  /// The command it ran ended with a status other than 0; `output` is the end
  /// of what it wrote.
  case exited(code: Int32, output: String)

  public var errorDescription: String? {
    switch self {
    case .refused(let words): words
    case .exited(let code, let output): "Failed with exit code \(code)." + (output.isEmpty ? "" : "\n\(output)")
    }
  }

  /// What went wrong in an HSR answer's bytes: its error, or a command which
  /// ended with another status than 0; nil when the call worked.
  init?(answer bytes: Data) throws {
    let answer = try KtenDecoder().decode(Answer.self, from: bytes)
    if let error = answer.error {
      self = .refused(error)
      return
    }
    guard let payload = answer.payload, case .object(let members) = try KtenBinaryCodec.decode(payload),
      Set(members.keys) == ["exitCode", "output"]
    else { return nil }
    let result = try KtenDecoder().decode(CommandResult.self, from: payload)
    guard result.exitCode != 0 else { return nil }
    self = .exited(code: result.exitCode, output: String(result.output.suffix(Self.mostOutput)))
  }

  /// The most characters of a failed command's output a person is shown.
  private static let mostOutput = 300

  /// The parts of an HSR answer that say whether the call worked.
  private struct Answer: Decodable {
    var error: String?
    var payload: Data?
  }

  /// A command's answer, as `HSRCommandResult` writes it.
  private struct CommandResult: Decodable {
    var exitCode: Int32
    var output: String
  }
}
