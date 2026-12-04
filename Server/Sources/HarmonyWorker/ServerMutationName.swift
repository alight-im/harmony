import KwiftDB

/// The server-only mutations server code writes through (docs/DATA.md,
/// Worker and Server setup). They run on the replication leader; clients
/// cannot call them: the server answers `noSuchFunction`.
public enum ServerMutationName: String, CaseIterable, Sendable {
  /// Claims a queued `reply` command and starts its assistant message.
  case replyClaim = "harmony-reply-claim"
  /// Appends one chunk to a reply's text or thinking stream.
  case replyAppend = "harmony-reply-append"
  /// Replaces a streaming reply's tool parts.
  case replyParts = "harmony-reply-parts"
  /// Renews a running command's lease.
  case replyRenew = "harmony-reply-renew"
  /// Ends a reply: final text, state, command and conversation.
  case replyFinish = "harmony-reply-finish"
  /// Requeues commands whose instance stopped running them.
  case replyRecover = "harmony-reply-recover"
  /// Completes a queued `stop` command.
  case stopComplete = "harmony-stop-complete"
  /// Saves an agent transcript.
  case sessionSave = "harmony-session-save"
  /// Creates Harmony's tables, or checks they match.
  case schemaInstall = "harmony-schema-install"
  /// Replaces the `providers` table with this server's model catalog.
  case catalogPublish = "harmony-catalog-publish"
  /// Adds a fact to a person's memories unless they already hold it.
  case memoryRemember = "harmony-memory-remember"
  /// Writes the librarian's new profile document.
  case memoryDocumentWrite = "harmony-memory-document-write"
  /// Creates or replaces a memory page the librarian or a reply wrote.
  case memoryPageWrite = "harmony-memory-page-write"
  /// Records the memory a model's prompt cache holds, and until when.
  case promptCachePin = "harmony-prompt-cache-pin"
  /// Takes a queued librarian ask for this instance to answer.
  case librarianAskClaim = "harmony-librarian-ask-claim"
  /// Writes a librarian ask's answer, or why there is none.
  case librarianAskFinish = "harmony-librarian-ask-finish"
  /// Deletes librarian asks older than an hour.
  case librarianAsksPrune = "harmony-librarian-asks-prune"
  /// Deletes device log lines the server has written to its log.
  case deviceLogsPrinted = "harmony-device-logs-printed"
  /// Writes one model request's usage row (docs/USAGE.md).
  case modelUsageRecord = "harmony-model-usage-record"
  /// Removes usage rows past their ninety days.
  case modelUsagePrune = "harmony-model-usage-prune"
  /// Records where the Cloud worker left an account's sandbox.
  case cloudUpdate = "harmony-cloud-update"
  /// Asks for an account's Cloud to run (first use, a reply on Cloud).
  case cloudWant = "harmony-cloud-want"
  /// Creates or replaces a `model_logins` row (sign-in, refresh).
  case modelLoginSave = "harmony-model-login-save"
  /// Deletes rows of `model_logins` nothing can read, hourly.
  case modelLoginsPrune = "harmony-model-logins-prune"
  /// Sets a login's usage windows, `quotaUpdated` and `limited`.
  case modelLoginUsage = "harmony-model-login-usage"
  /// Sets the model ids a login's provider listed for it.
  case modelLoginServed = "harmony-model-login-served"
  /// Advances a sign-in request.
  case modelLoginRequestUpdate = "harmony-model-login-request-update"
  /// Records the login a provider served a conversation with.
  case conversationLogin = "harmony-conversation-login"
  /// Writes a conversation's generated title unless it was renamed meanwhile.
  case conversationTitle = "harmony-conversation-title"
  /// Adds a queued `tunnel_calls` row.
  case tunnelCallStart = "harmony-tunnel-call-start"
  /// Moves a call that is not done to `cancelled`.
  case tunnelCallCancel = "harmony-tunnel-call-cancel"
  /// Deletes calls that ended more than a day ago.
  case tunnelCallsPrune = "harmony-tunnel-calls-prune"
  /// Adds HSR tool names to a conversation's `loadedTools`.
  case conversationLoadedTools = "harmony-conversation-loaded-tools"
  /// Sets how full a conversation's context is.
  case conversationContext = "harmony-conversation-context"
  /// Answers a working conversation's steering and clears it.
  case steeringTake = "harmony-steering-take"
  /// Reports a sub-agent's ended reply to its parent.
  case agentReport = "harmony-agent-report"
  /// Switches a chat to Work for its reply's `switch_to_work` call.
  case workSwitch = "harmony-work-switch"
  /// Marks the server's owner account.
  case accountOwner = "harmony-account-owner"
  /// Links an outside sign-in identity to its Harmony account, once.
  case accountIdentityLink = "harmony-account-identity-link"
  /// Records the Alight programs an account's token carried.
  case accountPrograms = "harmony-account-programs"
  /// Publishes the operator's Apps and gives every account the built-in ones.
  case appCatalogPublish = "harmony-app-catalog-publish"
  /// Indexes the next conversations of an account written before the
  /// search index.
  case searchBackfill = "harmony-search-backfill"
  /// Creates or replaces a page for an owner, for chat tools (docs/PAGES.md).
  case pageWrite = "harmony-page-write"
  /// Deletes a page for an owner.
  case pageRemove = "harmony-page-remove"
  /// Fires a due timer of the scheduler (docs/SCHEDULER.md).
  case timerFire = "harmony-timer-fire"
  /// Delegates one assignment from an active Chat Bot reply.
  case delegateBot = "harmony-delegate-bot"
  /// Renames the Chat Bot from its own reply, when the person names it.
  case nameBot = "harmony-name-bot"
  /// Sends a due scheduled run to a computer.
  case pluginRunSend = "harmony-plugin-run-send"
  /// Ends a sent run's attempt.
  case pluginRunSettle = "harmony-plugin-run-settle"
  /// Deletes scheduled runs and finished timers past their age.
  case scheduledRunsPrune = "harmony-scheduled-runs-prune"
  /// Sends a code review's adapter call to its Work folder's computer
  /// (docs/REVIEW.md, The pipeline).
  case reviewCallStart = "harmony-review-call-start"
  /// Ends a code review's failed adapter call: later, or the review fails.
  case reviewCallFailed = "harmony-review-call-failed"
  /// Sets or clears why a code review waits.
  case reviewWait = "harmony-review-wait"
  /// Stores a review's snapshot and starts its reviewer sessions.
  case reviewSnapshot = "harmony-review-snapshot"
  /// Stores the reviewers' reports and starts the final review session.
  case reviewJudge = "harmony-review-judge"
  /// Sends the final review back its unreadable answer's reason.
  case reviewJudgeAgain = "harmony-review-judge-again"
  /// Stores a review's decision.
  case reviewDecide = "harmony-review-decide"
  /// Stores what the adapter did with the decision.
  case reviewPublished = "harmony-review-published"
  /// Ends a review as failed.
  case reviewFail = "harmony-review-fail"
  /// Moves an idle conversation's messages out of KwiftDB into an immutable cold blob.
  case conversationArchive = "harmony-conversation-archive"
  /// Restores a cold conversation's messages back into KwiftDB and resets its timer.
  case conversationHydrate = "harmony-conversation-hydrate"
}

/// The identity worker mutations run as.
enum WorkerIdentity {
  static let value = Value.text("harmony-worker")
}
