import AlightUIOutsiderUI
import StoreKit
import SwiftUI

/// Upgrading, downgrading and restoring App Store plans.
///
/// Stub: the plan and renewal lines, buying and restoring need the server's
/// account data, so the buttons are disabled.
struct PlansView: View {
  @State private var planStore = PlanStore()
  #if os(iOS)
    @State private var managing = false
  #endif
  @Environment(\.openURL) private var openURL

  var body: some View {
    AlightSettingsPage {
      if planStore.products.isEmpty, planStore.error == nil {
        Section { ProgressView().frame(maxWidth: .infinity) }
      }
      ForEach(planStore.products, id: \.id) { product in
        PlanCard(product: product, current: false, busy: false, disabled: true) {}
      }
      AlightSettingsSection(
        footer: planStore.error
          ?? "Plans renew every month until cancelled in your App Store account settings. Buying a plan isn't available yet."
      ) {
        Button("Restore purchases") {}
          .disabled(true)
        Button("Manage subscription", action: manage)
      }
    }
    .navigationTitle("Plan")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .manageSubscriptionsSheet(isPresented: $managing)
    #endif
    .task { await planStore.load() }
  }

  private func manage() {
    #if os(iOS)
      managing = true
    #else
      if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
        openURL(url)
      }
    #endif
  }
}

private struct PlanCard: View {
  let product: Product
  let current: Bool
  let busy: Bool
  let disabled: Bool
  let buy: () -> Void

  private var features: String {
    switch PlanStore.tier(of: product) {
    case "pro":
      "Most models up to Sonnet and Opus class, web search, files, vision, images and 20 GB of storage."
    case "max5x":
      "Five times Pro's usage, Work and 100 GB of storage."
    case "max10x":
      "Ten times Pro's usage, every model including the premium ones, and 200 GB of storage."
    default:
      product.description
    }
  }

  var body: some View {
    Section {
      LabeledContent(product.displayName, value: "\(product.displayPrice)/month")
      Text(features)
        .font(.footnote)
        .foregroundStyle(.secondary)
      Button(action: buy) {
        if busy {
          ProgressView()
        } else {
          Text(current ? "Current plan" : "Subscribe")
        }
      }
      .disabled(current || disabled)
    }
  }
}
