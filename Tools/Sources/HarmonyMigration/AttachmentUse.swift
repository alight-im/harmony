/// An attachment seen on a message while folding a thread; the file row it needs is derived from it when V1 kept no `file.<id>` setting.
struct AttachmentUse: Sendable, Equatable {
  var attachment: LegacyAttachment
  var message: String
  var created: Int64
}
