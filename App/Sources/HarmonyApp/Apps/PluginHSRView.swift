import SwiftUI

/// An App's HSR plugin (PLUGIN_ARCHITECTURE.md, The Plugins page): what it
/// may do, the accounts connected to it once enabled, and the link to its
/// functions.
struct PluginHSRView: View {
  let plugin: Plugin
  let open: (AppsDestination) -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        header
        row {
          Text("Permissions").font(AppsStyle.body).foregroundStyle(.secondary)
          Spacer(minLength: 8)
          Text(plugin.permission).font(AppsStyle.body).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .background(AppsStyle.card, in: Capsule())
        .padding(.top, 18)

        row {
          Text("Functions").font(AppsStyle.body).foregroundStyle(.primary)
          Spacer(minLength: 8)
          Text("\(plugin.functions.count)").font(AppsStyle.body).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .background(AppsStyle.card, in: Capsule())
        .appsTapTarget("Functions") { open(.pluginFunctions(plugin.id)) }
        .padding(.top, 12)

        if plugin.isEnabled && !plugin.accounts.isEmpty {
          Text("Connected accounts")
            .font(AppsStyle.sectionTitle)
            .padding(.top, 34)
            .padding(.bottom, 14)
            .accessibilityAddTraits(.isHeader)
          VStack(spacing: 0) {
            ForEach(plugin.accounts) { account in
              row {
                AccountBadge(account: account)
                Text(account.name).font(AppsStyle.body)
              }
            }
          }
          .padding(.horizontal, 20)
          .background(AppsStyle.card, in: RoundedRectangle(cornerRadius: AppsStyle.cardRadius, style: .continuous))
        }
      }
      .padding(.horizontal, 20)
      .padding(.top, 12)
      .padding(.bottom, 32)
    }
    .scrollIndicators(.hidden)
    .background(AppsStyle.page.ignoresSafeArea())
    .navigationTitle("HSR")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 0) {
      PluginIconView(icon: plugin.icon, size: AppsStyle.headerIcon)
      Text(plugin.name)
        .font(.system(size: 26, weight: .semibold))
        .padding(.top, 18)
      Text(plugin.tagline)
        .font(AppsStyle.body)
        .foregroundStyle(.secondary)
        .padding(.top, 4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .background(AppsStyle.card, in: RoundedRectangle(cornerRadius: AppsStyle.cardRadius, style: .continuous))
  }

  private func row(@ViewBuilder content: () -> some View) -> some View {
    HStack(spacing: 16) {
      content()
      Image(systemName: "chevron.right")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(.tertiary)
    }
    .frame(minHeight: AppsStyle.cardRowHeight + 6)
    .contentShape(Rectangle())
  }
}
