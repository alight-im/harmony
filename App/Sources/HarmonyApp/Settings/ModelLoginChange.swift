import Foundation
import HarmonyCore

/// One edit to the account's model logins, applied from a view's `.task` so
/// no unstructured task is needed.
struct ModelLoginChange: Hashable {
  enum Kind: Hashable {
    case remove(String)
    case order([String])
    case keepConversations(Bool, ModelLoginProvider)
  }

  private let serial = UUID()
  let kind: Kind

  init(_ kind: Kind) { self.kind = kind }
}
