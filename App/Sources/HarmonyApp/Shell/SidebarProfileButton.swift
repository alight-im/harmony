import SwiftUI

/// The round profile button at the sidebar's bottom left; it opens settings.
struct SidebarProfileButton: View {
  var user: HarmonyUser?
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(initials)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .frame(width: Constants.floatingButtonSize, height: Constants.floatingButtonSize)
        .glassEffect(.regular.interactive(), in: Circle())
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Settings")
  }

  private var initials: String {
    guard let user else { return "H" }
    let parts = user.displayName.split(separator: " ")
    if parts.count >= 2 {
      return "\(parts[0].prefix(1))\(parts[1].prefix(1))".uppercased()
    }
    return String(parts.first?.prefix(1) ?? "H").uppercased()
  }
}
