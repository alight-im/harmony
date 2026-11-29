import HarmonyCore
import HarmonyClient
import SwiftUI

/// The top of Settings, as the Apple Account page draws it: the person's
/// picture, large, with Edit on it (``ProfilePictureSheet``), then their
/// name and, when it differs, their email address.
struct SettingsProfileHeader: View {
  let user: HarmonyUser
  @State private var isEditingPicture = false

  var body: some View {
    VStack(spacing: 12) {
      Button { isEditingPicture = true } label: {
        ProfilePicture(name: user.displayName, size: 96)
          .overlay(alignment: .bottom) {
            Text("Edit")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(.white)
              .frame(width: 96, height: 22)
              .background(.black.opacity(0.4))
          }
          .clipShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Edit profile picture")
      VStack(spacing: 2) {
        Text(user.displayName)
          .font(.title2.weight(.bold))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
        if let email = user.email, email != user.displayName {
          Text(email)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
    }
    .frame(maxWidth: .infinity)
    .sheet(isPresented: $isEditingPicture) {
      ProfilePictureSheet(name: user.displayName)
    }
  }
}
