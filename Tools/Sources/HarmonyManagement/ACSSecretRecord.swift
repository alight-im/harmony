/// A secret's metadata as ACS answers it (`GET v1/secrets/<id-or-name>`):
/// never its value, and its versions' sealed payloads blanked.
struct ACSSecretRecord: Decodable, Sendable, Equatable {
  /// One stored version: its number only.
  struct Version: Decodable, Sendable, Equatable {
    var version: Int
  }

  /// The secret id, which writes and deletes go to.
  var id: String
  /// Its name.
  var name: String
  /// Whether it is disabled; a disabled secret resolves to nothing.
  var disabled: Bool
  /// Its versions, oldest first.
  var versions: [Version]
}
