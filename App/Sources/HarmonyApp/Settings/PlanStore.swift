import Foundation
import Observation
import StoreKit

/// The plans sold in the App Store.
///
/// Stub: the original sent every transaction to the server, which has no
/// endpoint for it in the new data model. Products still load from the App
/// Store so the cards show, but nothing can be bought or restored.
@MainActor
@Observable
final class PlanStore {
  /// The plan tiers, cheapest first.
  static let tiers = ["pro", "max5x", "max10x"]

  private(set) var products: [Product] = []
  /// Set when the App Store did not answer.
  private(set) var error: String?

  /// The App Store product id of `tier`.
  static func productId(for tier: String) -> String {
    "\(Bundle.main.bundleIdentifier ?? "").\(tier).monthly"
  }

  /// The tier `product` sells.
  static func tier(of product: Product) -> String? {
    tiers.first { productId(for: $0) == product.id }
  }

  /// Loads the products from the App Store.
  private(set) var loaded = false
  private var loading = false
  func load(force: Bool = false) async {
    guard !loading, force || !loaded else { return }
    loading = true
    defer { loading = false }
    do {
      let loaded = try await Product.products(for: Self.tiers.map(Self.productId(for:)))
      self.loaded = true
      error = nil
      products = Self.tiers.compactMap { tier in
        loaded.first { $0.id == Self.productId(for: tier) }
      }
    } catch {
      self.error = "The App Store didn't answer. Try again later."
    }
  }
}
