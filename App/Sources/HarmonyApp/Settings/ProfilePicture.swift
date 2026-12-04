import AlightUIInternalUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// The account's picture: the photo it chose (`preferences.avatar`, a file
/// in its file store) or, without one, its initials. A circle of `size`.
struct ProfilePicture: View {
  let name: String
  var size: CGFloat
  @Environment(AppModel.self) private var app

  var body: some View {
    Group {
      if let avatar = app.preferences.avatar {
        AttachmentImageView(file: avatar, maxPixels: size * 3)
      } else {
        AlightAccountAvatar(name: name, size: size)
      }
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .accessibilityHidden(true)
  }
}
