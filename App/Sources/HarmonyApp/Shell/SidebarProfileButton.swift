import HarmonyCore
import HarmonyClient
import AlightUIOutsiderUI
import SwiftUI

/// The round profile button at the sidebar's bottom: a glass button with the
/// person's own picture nested inside it, ringed by the glass (their
/// initials while it loads, or when they have none). It opens settings.
struct SidebarProfileButton: View {
  var user: HarmonyUser?
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Self.picture(for: user)
        .frame(width: Self.pictureSize, height: Self.pictureSize)
        .clipShape(Circle())
        .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
        .glassCircle()
        .expandedTapArea(Constants.floatingButtonTapOutset)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Settings")
  }

  /// The picture's side: inset in the glass so a ring of it shows around.
  static let pictureSize: CGFloat = AlightMetrics.floatingButtonSize - 10

  /// The account's picture: the photo it chose, or its initials.
  @ViewBuilder static func picture(for user: HarmonyUser?) -> some View {
    if let url = user?.avatarURL {
      AsyncImage(url: url) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        ProfilePicture(name: user?.displayName ?? "Harmony", size: Self.pictureSize)
      }
    } else {
      ProfilePicture(name: user?.displayName ?? "Harmony", size: Self.pictureSize)
    }
  }
}
