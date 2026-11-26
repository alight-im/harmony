import Foundation

extension HarmonyUser {
  /// The fields kept in user defaults for the remembered account.
  var rememberedFields: [String: String] {
    var fields = ["id": id, "displayName": displayName]
    fields["email"] = email
    fields["avatarURL"] = avatarURL?.absoluteString
    return fields
  }

  /// The remembered account, or nil when `fields` holds none.
  init?(remembered fields: [String: Any]?) {
    guard let fields, let id = fields["id"] as? String, let displayName = fields["displayName"] as? String else {
      return nil
    }
    self.init(
      id: id, displayName: displayName, email: fields["email"] as? String,
      avatarURL: (fields["avatarURL"] as? String).flatMap(URL.init(string:)))
  }
}
