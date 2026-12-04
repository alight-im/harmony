import Foundation

/// The signed-in person, as the sidebar and settings show them.
struct HarmonyUser: Equatable, Identifiable {
  /// The Harmony account: the owner of every row, which names the replica.
  /// For someone who used Harmony through Clerk it is still their Clerk user
  /// id; the server links their Alight Account to it (docs/DATA.md, Sign-in).
  let id: String
  /// The specific account selection and server that verified this owner.
  let request: LinkRequest
  let displayName: String
  let email: String?
  let organization: String?
  let avatarURL: URL?

  init(owner: String, request: LinkRequest, profile: DeviceAccountProfile) {
    self.id = owner
    self.request = request
    self.displayName = profile.displayName
    self.email = profile.email
    self.organization = profile.organization
    self.avatarURL = nil
  }
}
