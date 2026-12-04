import HarmonyCore

/// The action in flight belongs to the failed turn, independent of the draft.
enum ReplyFailureRequests: Equatable {
  case retry(ModelRoute?, String?)
  case dismiss
}
