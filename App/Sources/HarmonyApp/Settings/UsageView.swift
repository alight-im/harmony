import AlightUI
import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// How much of the plan is used: one limit per row, with a bar and when it
/// starts over (docs/DATA.md, Accounts: What the apps show).
struct UsageDetailView: View {
  @Environment(AppModel.self) private var app
  /// The account's linked model logins, each with its usage windows.
  @State private var logins: [ModelLogin] = []
  @State private var loginsFailure: String?

  var body: some View {
    AlightSettingsPage {
      if let account = app.account {
        // Windows close with time, not with a change on the server.
        TimelineView(.periodic(from: .now, by: 60)) { context in
          planCards(account, now: Int64(context.date.timeIntervalSince1970 * 1000))
        }
      } else {
        AlightSettingsSection("Plan", footer: app.accountFailure.map { "Couldn't load your plan: \($0)" }) {
          LabeledContent("Plan", value: "Loading…")
        }
      }
      ForEach(logins) { login in
        SubscriptionQuotaSection(login: login)
      }
      if let loginsFailure {
        AlightSettingsSection("Model logins", footer: "Couldn't load them: \(loginsFailure)") { EmptyView() }
      }
      if let spend = app.account?.spend {
        AlightSettingsSection("At API prices", footer: "Every reply, whatever login served it.") {
          UsageValueRow(title: "This month", value: Double(spend.monthUsed) / 1_000_000)
          UsageValueRow(title: "All time", value: Double(spend.total) / 1_000_000)
        }
      }
    }
    .task {
      do {
        for try await records in app.connection.modelLogins().values {
          logins = records
          loginsFailure = nil
        }
      } catch is CancellationError {
        return  // The page closed.
      } catch {
        loginsFailure = "\(error)"
      }
    }
    .navigationTitle("Usage and limits")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  /// The plan's windows, which count only models Harmony serves.
  @ViewBuilder private func planCards(_ account: AccountStanding, now: Int64) -> some View {
    let footer = account.limited
      ? "Counts only models Harmony serves. Your own logins have their limits below."
      : "Your limits don't stop you unless enforced on the Developer page."
    AlightSettingsSection(account.planName, footer: footer) {
      row("Current session", account.fiveHour, now: now)
      row("Weekly", account.weekly, now: now)
    }
  }

  private func row(_ title: String, _ window: AccountWindow, now: Int64) -> some View {
    UsageLimitRow(
      title: title, share: window.fraction(at: now),
      resetsAt: window.resets(at: now).map { Date(timeIntervalSince1970: Double($0) / 1000) })
  }
}

/// A limit: its name, the share used, a thick bar and when it resets.
struct UsageLimitRow: View {
  let title: String
  let share: Double?
  let resetsAt: Date?

  init(title: String, share: Double?, resetsAt: Date?) {
    self.title = title
    self.share = share
    self.resetsAt = resetsAt
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      LabeledContent(title, value: share.map { "\(Int(($0 * 100).rounded()))% used" } ?? "No limit")
      if let share {
        UsageBar(share: share)
      }
      if let resetsAt, share != nil {
        Text(resetText(resetsAt))
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
  }

  private func resetText(_ date: Date) -> String {
    let seconds = Int(date.timeIntervalSinceNow)
    if seconds <= 0 { return "Resets now" }
    if seconds < 24 * 3600 {
      let hours = seconds / 3600
      let minutes = (seconds % 3600) / 60
      return hours > 0 ? "Resets in \(hours) hr \(minutes) min" : "Resets in \(minutes) min"
    }
    return "Resets \(date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))"
  }
}

private struct UsageBar: View {
  let share: Double

  private var tint: Color {
    share >= 0.8 ? .harmonyProgressHigh : .harmonyProgress
  }

  var body: some View {
    ProgressView(value: min(max(share, 0), 1))
      .tint(tint)
  }
}

private struct UsageValueRow: View {
  let title: String
  let value: Double

  var body: some View {
    LabeledContent(title) {
      Text(value, format: .currency(code: "USD")).monospacedDigit()
    }
  }
}
