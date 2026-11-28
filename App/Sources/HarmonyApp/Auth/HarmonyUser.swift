import Foundation

/// The signed-in person, as the sidebar and settings show them.
struct HarmonyUser: Equatable, Identifiable {
  /// The Harmony account: the owner of every row, which names the replica.
  /// For someone who used Harmony through Clerk it is still their Clerk user
  /// id; the server links their Alight Account to it (docs/DATA.md, Sign-in).
  let id: String
  /// The Alight Account's subject, or nil for an account remembered from
  /// before Alight Account.
  let subject: String?
  let displayName: String
  let email: String?
  let avatarURL: URL?

  init(id: String, subject: String?, displayName: String, email: String?, avatarURL: URL? = nil) {
    self.id = id
    self.subject = subject
    self.displayName = displayName
    self.email = email
    self.avatarURL = avatarURL
  }

  /// `profile`'s person, signed in as the Harmony account `owner`.
  init(owner: String, profile: DeviceAccountProfile) {
    self.init(id: owner, subject: profile.subject, displayName: profile.displayName, email: profile.email)
  }

  /// Whether this remembered account is `profile`'s: the same Alight
  /// Account, or — for an account remembered from before Alight Account —
  /// the same email address, which the server links by.
  func belongs(to profile: DeviceAccountProfile) -> Bool {
    if let subject { return subject == profile.subject }
    guard let email, let other = profile.email else { return false }
    return email.caseInsensitiveCompare(other) == .orderedSame
  }
}
