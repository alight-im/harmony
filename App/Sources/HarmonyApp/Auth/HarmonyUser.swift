import ClerkKit
import Foundation

/// The signed-in person, as the sidebar and settings show them.
struct HarmonyUser: Equatable, Identifiable {
  /// The Clerk user id.
  let id: String
  let displayName: String
  let email: String?
  let avatarURL: URL?

  init(id: String, displayName: String, email: String?, avatarURL: URL?) {
    self.id = id
    self.displayName = displayName
    self.email = email
    self.avatarURL = avatarURL
  }

  init(clerk user: User) {
    let name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ")
    let email = user.primaryEmailAddress?.emailAddress
    self.init(
      id: user.id,
      displayName: name.isEmpty ? (user.username ?? email ?? "You") : name,
      email: email,
      avatarURL: URL(string: user.imageUrl)
    )
  }
}
