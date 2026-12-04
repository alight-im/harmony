import HarmonyCore
import SwiftUI

/// One linked login: its provider address or label, and whether it can serve
/// requests now.
struct ModelLoginRow: View {
  let login: ModelLogin

  var body: some View {
    HStack(spacing: 12) {
      ProviderLoginMark(provider: login.provider)
      VStack(alignment: .leading, spacing: 2) {
        Text(login.email)
        Text(status)
          .font(.footnote)
          .foregroundStyle(isOut ? .red : .secondary)
      }
    }
  }

  private var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

  /// The time its usage returns, when it is out now.
  private var returns: Int64? {
    let waits =
      [login.limited].compactMap(\.self)
      + (login.windows ?? []).filter { $0.used >= 100 && $0.applies(to: nil, provider: login.provider) }.compactMap(\.resets)
    return waits.filter { $0 > now }.max()
  }

  private var isOut: Bool { returns != nil }

  private var status: String {
    if let returns {
      let date = Date(timeIntervalSince1970: Double(returns) / 1000)
      return "Out of usage until \(date.formatted(date: .omitted, time: .shortened))"
    }
    guard let fullest = login.windows?.max(by: { $0.used < $1.used }) else { return "Ready" }
    return
      "\(Int(fullest.used.rounded()))% of \(SubscriptionQuotaSection.title(of: fullest).lowercased()) used"
  }
}
