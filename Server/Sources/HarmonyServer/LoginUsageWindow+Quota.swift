import AISubscriptions
import Foundation
import HarmonyCore

extension LoginUsageWindow {
  /// The window as a response's rate-limit headers reported it.
  init(_ window: SubscriptionQuotaWindow) {
    self.init(
      name: window.name,
      used: window.usedPercent,
      resets: window.resetsAt.map { Int64($0.timeIntervalSince1970 * 1000) },
      minutes: window.minutes.map(Int64.init))
  }
}
