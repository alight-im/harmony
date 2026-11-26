/// A file attached to a V1 message.
struct LegacyAttachment: Sendable, Equatable {
  var id: String
  var filename: String
  var mime: String
  var size: Int64

  init(_ value: LegacyValue) {
    id = value.text("id")
    filename = value.text("filename")
    mime = value.text("mime")
    size = value.int("size")
  }
}
