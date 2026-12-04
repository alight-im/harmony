import AlightUIOutsiderUI
import SwiftUI

/// A connected account's picture, or its initial on a gray circle.
struct AccountBadge: View {
  let account: PluginAccount

  var body: some View {
    Group {
      if let avatar = account.avatar {
        AsyncImage(url: avatar) { $0.resizable().scaledToFill() } placeholder: { initial }
      } else {
        initial
      }
    }
    .frame(width: 30, height: 30)
    .clipShape(Circle())
    .accessibilityHidden(true)
  }

  private var initial: some View {
    Text(account.name.prefix(1).uppercased())
      .font(.system(size: 14, weight: .semibold))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .alightSurface(.tinted(AppsStyle.tile))
  }
}
