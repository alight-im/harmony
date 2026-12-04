import Foundation
import HarmonyClient
import HarmonyCore
import SwiftUI

extension ChatMessage {
  /// Whether the Bot thread leaves it out: a check-in that found nothing to
  /// say, or the check-in event that woke it.
  var isQuietBotTurn: Bool {
    switch role {
    case .assistant:
      return text.trimmingCharacters(in: .whitespacesAndNewlines) == BotMutations.quietAnswer
    case .system:
      let kinds = record.parts.compactMap(\.event?.kind)
      return !kinds.isEmpty && kinds.allSatisfy { $0 == .checkIn }
    case .user:
      return false
    }
  }

  /// Whether it arrived in the last few seconds, so it is shown arriving.
  var isFreshArrival: Bool {
    Date().timeIntervalSince1970 * 1000 - Double(record.updated) < 15_000
  }
}
