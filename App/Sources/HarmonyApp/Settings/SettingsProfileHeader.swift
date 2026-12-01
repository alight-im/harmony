import SwiftUI

/// The top of Settings: the person's picture and name.
struct SettingsProfileHeader: View {
  let user: HarmonyUser

  var body: some View {
    VStack(spacing: 10) {
      AsyncImage(url: user.avatarURL) { image in
        image.resizable().scaledToFill()
      } placeholder: {
        AccountAvatar(name: user.displayName, size: 76)
      }
      .frame(width: 76, height: 76)
      .clipShape(Circle())
      Text(user.displayName)
        .font(.title3.weight(.semibold))
    }
    .frame(maxWidth: .infinity)
  }
}
