import AlightUIOutsiderUI
import HarmonyCore
import SwiftUI

/// One linked login's subscription usage, as its latest response reported
/// it: a bar per window and when it starts over.
struct SubscriptionQuotaSection: View {
  let login: ModelLogin

  var body: some View {
    AlightSettingsSection("\(login.provider.title) · \(login.email)", footer: footer) {
      ForEach(login.windows ?? [], id: \.name) { window in
        UsageLimitRow(
          title: Self.title(of: window),
          share: window.used / 100,
          resetsAt: window.resets.map { Date(timeIntervalSince1970: Double($0) / 1000) })
      }
    }
  }

  private var footer: String {
    let now = Int64(Date().timeIntervalSince1970 * 1000)
    if let limited = login.limited, limited > now {
      let date = Date(timeIntervalSince1970: Double(limited) / 1000)
      return "Out of usage until \(date.formatted(date: .omitted, time: .shortened))"
    }
    guard let updated = login.quotaUpdated else { return "No usage reported yet" }
    let date = Date(timeIntervalSince1970: Double(updated) / 1000)
    return "Updated \(date.formatted(.relative(presentation: .named)))"
  }

  /// The window's name the way the limits page words it: the five-hour
  /// window is the session, the seven-day one the week.
  static func title(of window: LoginUsageWindow) -> String {
    switch (window.name, window.minutes) {
    case (_, 300?), ("5h", _): "Current session"
    case ("7d", _), ("secondary", 10_080?), ("primary", 10_080?): "Weekly"
    case ("7d_fable", _): "Weekly · Fable"
    case ("7d_haiku", _): "Weekly · Haiku"
    case ("7d_opus", _): "Weekly · Opus"
    case ("7d_sonnet", _): "Weekly · Sonnet"
    case (_, let minutes?) where minutes % 1440 == 0: "\(minutes / 1440)-day window"
    case (_, let minutes?) where minutes % 60 == 0: "\(minutes / 60)-hour window"
    default: window.name
    }
  }
}
