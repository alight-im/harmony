import Foundation
import HarmonyClient
import HarmonyCore
import HarmonyHSR

/// `HSR.librarian.ask` for a script on this computer: the request is queued
/// for the librarian through the computer's connection and the answer is
/// followed until a worker writes it (docs/DATA.md, Asking the librarian).
struct LibrarianOperations: Sendable {
  /// How long an ask may take, in seconds.
  static let timeout: Int64 = 120

  let connection: HarmonyConnection
  /// The conversation the script works for: changes the librarian makes for
  /// it are not told back to it.
  let conversation: String?

  /// Runs `operation` and answers its result's HSR wire bytes (``HSRWire``).
  func perform(_ operation: String, payload: Data) async throws -> Data {
    guard operation == "librarian.ask" else { throw LibrarianOperationError.unsupported(operation) }
    let request = try HSRWire.decode(HSRLibrarianRequest.self, from: payload)
    let answer = try await connection.askLibrarian(
      request.request, conversation: conversation, timeout: Self.timeout, now: TunnelAgent.now)
    return try HSRWire.encode(HSRLibrarianAnswer(
      summary: answer.summary,
      mentions: answer.mentions.map { HSRLibrarianMention(page: $0.page, text: $0.text) }))
  }
}
