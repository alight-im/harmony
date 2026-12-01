import Foundation

extension HarmonyUser {
  /// The fields kept in user defaults for the remembered account.
  var rememberedFields: [String: String] {
    var fields = ["id": id, "displayName": displayName]
    fields["subject"] = subject
    fields["email"] = email
    fields["avatarURL"] = avatarURL?.absoluteString
    return fields
  }

  /// The remembered account, or nil when `fields` holds none. Accounts
  /// remembered before Alight Account have no subject.
  init?(remembered fields: [String: Any]?) {
    guard let fields, let id = fields["id"] as? String, let displayName = fields["displayName"] as? String else {
      return nil
    }
    self.init(
      id: id, subject: fields["subject"] as? String, displayName: displayName, email: fields["email"] as? String,
      avatarURL: (fields["avatarURL"] as? String).flatMap(URL.init(string:)))
  }
}
