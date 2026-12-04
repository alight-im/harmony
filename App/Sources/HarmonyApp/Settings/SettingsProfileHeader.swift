import AlightUIInternalUI
import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import SwiftUI

/// The top of Settings (AlightUI's ``AlightSettingsProfileHeader``) with the
/// account's own picture, large, and Edit on it (``ProfilePictureSheet``).
struct SettingsProfileHeader: View {
  let user: HarmonyUser
  @State private var isEditingPicture = false

  var body: some View {
    AlightSettingsProfileHeader(name: user.displayName, email: user.email) {
      Button { isEditingPicture = true } label: {
        ProfilePicture(name: user.displayName, size: 96)
          .overlay(alignment: .bottom) {
            Text("Edit")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(.white)
              .frame(width: 96, height: 22)
              .alightSurface(.tinted(.black.opacity(0.4)))
          }
          .clipShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Edit profile picture")
      .sheet(isPresented: $isEditingPicture) {
        ProfilePictureSheet(name: user.displayName)
      }
    }
  }
}
