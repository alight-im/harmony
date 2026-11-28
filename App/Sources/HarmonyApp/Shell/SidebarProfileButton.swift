import SwiftUI

/// The round profile button at the sidebar's bottom: a glass button with the
/// person's own picture nested inside it, ringed by the glass (their
/// initials while it loads, or when they have none). It opens settings.
struct SidebarProfileButton: View {
  var user: HarmonyUser?
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      picture
        .frame(width: Self.pictureSize, height: Self.pictureSize)
        .clipShape(Circle())
        .frame(width: Constants.floatingButtonSize, height: Constants.floatingButtonSize)
        .glassEffect(.regular.interactive(), in: Circle())
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Settings")
  }

  /// The picture's side: inset in the glass so a ring of it shows around.
  static let pictureSize: CGFloat = Constants.floatingButtonSize - 10

  @ViewBuilder private var picture: some View {
    if let url = user?.avatarURL {
      AsyncImage(url: url) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        initialsLabel
      }
    } else {
      initialsLabel
    }
  }

  private var initialsLabel: some View {
    Text(initials)
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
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
