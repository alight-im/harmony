import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// Every entitlement, forced on or off for the owner, or left to the plan
/// (docs/DATA.md, Accounts: Entitlements; `harmony-account-entitlement`).
struct DeveloperEntitlementsView: View {
  @Environment(AppModel.self) private var app
  @State private var query = ""
  @State private var failure: String?

  private var entitlements: [Entitlement] {
    guard !query.isEmpty else { return Entitlement.allCases }
    return Entitlement.allCases.filter {
      $0.title.localizedCaseInsensitiveContains(query) || $0.rawValue.localizedCaseInsensitiveContains(query)
    }
  }

  var body: some View {
    AlightSettingsPage {
      if let account = app.account {
        DevSection(
          title: "Overrides apply to your account on the server",
          footer: failure.map { "Couldn't change it: \($0)" }
            ?? (account.isOwner ? nil : "Only the server's owner can change these.")
        ) {
          ForEach(entitlements) { entitlement in
            row(entitlement, in: account)
          }
        }
      } else {
        DevSection(title: "Overrides apply to your account on the server") {
          DevRow(
            title: "Loading your account",
            detail: app.accountFailure.map { "Couldn't load it: \($0)" } ?? "Waiting for the server.")
        }
      }
    }
    .navigationTitle("Entitlement overrides")
    .searchable(text: $query)
  }

  private func row(_ entitlement: Entitlement, in account: AccountStanding) -> some View {
    let setting = Self.setting(of: entitlement, in: account)
    return LabeledContent {
      Menu {
        ForEach(AccountEntitlementChange.Setting.allCases) { value in
          Button {
            change(entitlement, to: value)
          } label: {
            if value == setting { Label(Self.title(of: value), systemImage: "checkmark") } else { Text(Self.title(of: value)) }
          }
        }
      } label: {
        Label(Self.title(of: setting), systemImage: "chevron.up.chevron.down")
          .labelStyle(TrailingIconLabelStyle())
      }
      .disabled(!account.isOwner)
    } label: {
      Text(entitlement.title).lineLimit(2)
      Text(account.allows(entitlement) ? "Currently on" : "Currently off")
    }
  }

  private func change(_ entitlement: Entitlement, to setting: AccountEntitlementChange.Setting) {
    Task {
      do {
        try await app.connection.changeEntitlement(
          AccountEntitlementChange(entitlement: entitlement.rawValue, setting: setting))
        failure = nil
      } catch {
        failure = explain(error)
      }
    }
  }

  private static func setting(of entitlement: Entitlement, in account: AccountStanding) -> AccountEntitlementChange.Setting {
    if account.grants.contains(entitlement.rawValue) { return .on }
    if account.revokes.contains(entitlement.rawValue) { return .off }
    return .plan
  }

  private static func title(of setting: AccountEntitlementChange.Setting) -> String {
    switch setting {
    case .plan: "Default"
    case .on: "On"
    case .off: "Off"
    }
  }
}

/// Where the owner's windows stand. Writing usage on the server is not in
/// the spec yet, so the page only shows it.
struct DeveloperUsageView: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    AlightSettingsPage {
      DevSection(
        title: "Current state",
        footer: "Simulating usage isn't specified yet (docs/DATA.md, Accounts)."
      ) {
        if let account = app.account {
          TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = Int64(context.date.timeIntervalSince1970 * 1000)
            VStack(spacing: 0) {
              DevValueRow(title: "Session", value: Self.share(account.fiveHour.fraction(at: now)))
              DevValueRow(title: "Weekly", value: Self.share(account.weekly.fraction(at: now)))
            }
          }
        } else {
          DevValueRow(title: "Account", value: app.accountFailure ?? "Loading…")
        }
      }
    }
    .navigationTitle("Usage")
  }

  private static func share(_ fraction: Double?) -> String {
    fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "No limit"
  }
}
