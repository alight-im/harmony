import Foundation

/// A Work conversation to push onto the Work tab's stack
/// (``AppModel/show(conversation:project:kind:)``). Each request is new, so
/// asking for the same conversation twice still opens it.
struct WorkOpenRequest: Equatable, Sendable {
  let id = UUID()
  let conversation: String
  let project: String?
}
