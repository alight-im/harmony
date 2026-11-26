import SwiftUI

/// One signed-in account: avatar, email or name, the plan under it when known,
/// and a trailing accessory.
struct AccountRow<Trailing: View>: View {
  let user: HarmonyUser
  /// The plan's name; `nil` until the server syncs plans (none do yet).
  var plan: String?
  @ViewBuilder let trailing: Trailing

  var body: some View {
    LabeledContent {
      trailing
    } label: {
      HStack(spacing: 12) {
        AccountAvatar(name: user.displayName)
        VStack(alignment: .leading, spacing: 2) {
          Text(user.email ?? user.displayName)
            .foregroundStyle(.primary)
            .lineLimit(1)
          if let plan {
            Text(plan)
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
      }
    }
  }
}
