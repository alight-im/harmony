import AlightPaperKit
import Foundation
import HarmonyCore
import KwiftDB

/// What `harmony-send` answers: the user message the queued reply answers.
public struct SentMessage: Sendable, Equatable {
  /// The new message's id, or for a retry the retried message's id. It is the
  /// conversation's new active leaf.
  public var answered: String

  public init(answered: String) { self.answered = answered }
}

/// What `harmony-stop` did.
public enum StopOutcome: Sendable, Equatable {
  /// A `stop` command was queued for the running reply.
  case requested
  /// The conversation had no reply queued or running.
  case nothingRunning
}

extension HarmonyConnection {
  /// Creates a project or changes it. The stored row shows in ``projects()``.
  public func saveProject(_ project: ProjectSave) async throws {
    _ = try await perform(.projectSave, project)
  }

  /// Deletes a project; its conversations, artifacts and pages stay, in no project.
  public func deleteProject(_ target: ProjectTarget) async throws {
    _ = try await perform(.projectDelete, target)
  }

  /// Creates a conversation, or renames, pins, archives, moves it or changes
  /// its model. The stored row shows in ``conversations()``.
  public func saveConversation(_ conversation: ConversationSave) async throws {
    _ = try await perform(.conversationSave, conversation)
  }

  /// Creates `target` as a chat of long messages, to try the app with.
  public func createTestChat(_ target: ConversationTarget) async throws {
    _ = try await perform(.testChatCreate, target)
  }

  /// Deletes a conversation and its messages.
  public func deleteConversation(_ target: ConversationTarget) async throws {
    _ = try await perform(.conversationDelete, target)
  }

  /// Clears a conversation's `unread`; answers whether it was set.
  @discardableResult
  public func markConversationRead(_ target: ConversationTarget) async throws -> Bool {
    guard let answer = try await perform(.conversationRead, target) else { return false }
    guard case .bool(let cleared) = answer else { throw HarmonyError.unexpectedAnswer }
    return cleared
  }

  /// Sends a report from the shake sheet; its screenshot is uploaded first
  /// (docs/DATA.md, Feedback reports).
  public func sendFeedback(_ report: FeedbackReportSave) async throws {
    _ = try await perform(.feedbackSend, report)
  }

  /// Sends a debug build's log lines for the server's log (``DeviceLogs``).
  public func sendDeviceLogs(_ batch: DeviceLogBatch) async throws {
    _ = try await perform(.deviceLog, batch)
  }

  /// Clears a conversation's `failure`; answers whether it was set.
  @discardableResult
  public func dismissConversationFailure(_ target: ConversationTarget) async throws -> Bool {
    guard let answer = try await perform(.conversationDismissFailure, target) else { return false }
    guard case .bool(let cleared) = answer else { throw HarmonyError.unexpectedAnswer }
    return cleared
  }

  /// Adds the user's message (new, edited, or retried) and queues a reply.
  ///
  /// Suspends until the server has answered, which while offline is after the
  /// next session connects; the message shows in the conversation's live
  /// queries at once. Cancelling the caller stops the wait, not the request.
  ///
  /// - Throws: ``HarmonyError/replyAlreadyRunning`` when the conversation
  ///   already has a reply queued or running.
  @discardableResult
  public func send(_ message: SendMessage) async throws -> SentMessage {
    if let sendRoute { return try await sendRoute(message) }
    let answer = try await perform(.send, message)
    guard let answered = message.retry ?? message.message else {
      throw HarmonyError.unexpectedAnswer
    }
    // `nil` means a previous session already applied the request; its answer
    // is the id the request itself names.
    if let answer {
      guard case .text(let id) = answer else { throw HarmonyError.unexpectedAnswer }
      return SentMessage(answered: id)
    }
    return SentMessage(answered: answered)
  }

  /// Asks the worker to name a conversation again from its current branch,
  /// replacing its title, a renamed one included (docs/DATA.md, Titles).
  public func retitle(_ request: RetitleConversation) async throws {
    _ = try await perform(.conversationRetitle, request)
  }

  /// Asks the worker to stop a conversation's running reply.
  @discardableResult
  public func stop(_ request: StopReply) async throws -> StopOutcome {
    guard let answer = try await perform(.stop, request) else { return .requested }
    guard case .bool(let queued) = answer else { throw HarmonyError.unexpectedAnswer }
    return queued ? .requested : .nothingRunning
  }

  /// Replaces the caller's preferences. The stored row shows in ``preferences()``.
  public func savePreferences(_ preferences: PreferencesSave) async throws {
    _ = try await perform(.preferencesSave, preferences)
  }

  /// Creates or replaces an artifact. The stored row shows in ``artifacts()``.
  public func saveArtifact(_ artifact: ArtifactSave) async throws {
    _ = try await perform(.artifactSave, artifact)
  }

  /// Deletes an artifact.
  public func deleteArtifact(_ target: ArtifactTarget) async throws {
    _ = try await perform(.artifactDelete, target)
  }

  /// Applies a browser change in a single replica transaction.
  @discardableResult
  public func changeBrowser(_ change: BrowserChange) async throws -> Bool {
    guard let answer = try await perform(.browserChange, change) else { return true }
    guard case .bool(let changed) = answer else { throw HarmonyError.unexpectedAnswer }
    return changed
  }

  /// The live archive page following the given cursor.
  public nonisolated func browserArchive(after: String? = nil) -> LiveQuery<[AppDataRecord]> {
    LiveQuery(connection: self, name: .browserArchive, arguments: ArchiveCursor(after: after))
  }

  /// Stores one durable value in the app's private KwiftDB namespace.
  public func saveAppData(_ value: AppDataSave) async throws {
    _ = try await perform(.appDataSave, value)
  }

  /// Deletes one value from the app's KwiftDB namespace.
  public func deleteAppData(_ target: AppDataTarget) async throws {
    _ = try await perform(.appDataDelete, target)
  }

  /// Creates or replaces a page and answers the stored row, with its new
  /// `version` (docs/PAGES.md, Operations).
  public func writePage(_ page: PageSave) async throws -> PageRecord {
    guard let value = try await perform(.pageSave, page) else { throw HarmonyError(refusal: "the page save was skipped") }
    return try ValueDecoder().decode(PageRecord.self, from: value)
  }

  /// Creates or replaces one of an App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  public func savePluginHook(_ hook: PluginHookSave) async throws {
    _ = try await perform(.pluginHookSave, hook)
  }

  /// Deletes one of an App's hooks.
  public func deletePluginHook(_ target: PluginHookTarget) async throws {
    _ = try await perform(.pluginHookDelete, target)
  }

  /// Schedules a delayed plugin run (PLUGIN_ARCHITECTURE.md, Delayed runs).
  public func schedulePluginRun(_ schedule: PluginRunSchedule) async throws {
    _ = try await perform(.pluginRunSchedule, schedule)
  }

  /// Cancels a delayed plugin run that has not fired; answers whether it did.
  public func cancelPluginRun(_ cancel: PluginRunCancel) async throws -> Bool {
    guard case .bool(let cancelled)? = try await perform(.pluginRunCancel, cancel) else { return false }
    return cancelled
  }

  /// Creates or replaces a page. The stored row shows in ``pages()``.
  public func savePage(_ page: PageSave) async throws {
    _ = try await perform(.pageSave, page)
  }

  /// Deletes a page.
  public func deletePage(_ target: PageTarget) async throws {
    _ = try await perform(.pageDelete, target)
  }

  /// Remembers a folder Work conversations can act in.
  public func saveWorkFolder(_ folder: WorkFolderSave) async throws {
    _ = try await perform(.workFolderSave, folder)
  }

  /// Changes only the source of an idle failed mount. The unsent turn stays
  /// intact until the person retries it.
  public func repairWorkFolder(in chat: ConversationRecord, folder: String, path: String) async throws {
    guard chat.canRepairMount, let source = chat.folder else { throw HarmonyError.mountChanged }
    let choice = WorkFolderRepair(
      conversation: chat.conversation, device: chat.device, source: source, revision: chat.updated,
      folder: folder, path: path, at: Minter.system.now())
    _ = try await perform(.workFolderRepair, choice)
  }

  /// Forgets a Work folder.
  public func deleteWorkFolder(_ target: WorkFolderTarget) async throws {
    _ = try await perform(.workFolderDelete, target)
  }

  /// Creates or changes one of the caller's bots (docs/BOTS.md, Definitions).
  @discardableResult
  public func saveBot(_ bot: BotSave) async throws -> BotRecord {
    guard let value = try await perform(.botSave, bot) else { throw HarmonyError(refusal: "Bot save skipped") }
    return try ValueDecoder().decode(BotRecord.self, from: value)
  }

  /// Edits fields of an existing Bot without changing its conversation.
  @discardableResult
  public func editBot(_ edit: BotEdit) async throws -> BotRecord {
    guard let value = try await perform(.botEdit, edit) else { throw HarmonyError(refusal: "Bot edit skipped") }
    return try ValueDecoder().decode(BotRecord.self, from: value)
  }

  /// Chooses the computer the Chat Bot runs on, or none.
  public func setBotComputer(_ choice: BotComputerSave) async throws {
    _ = try await perform(.botComputer, choice)
  }

  /// Saves an Agent Bot and queues its assignment on the reply worker atomically.
  @discardableResult
  public func startBot(_ bot: BotSave, schedule: TimerSchedule? = nil) async throws -> BotRecord {
    let launch = BotLaunch(bot, command: Minter.system.id(), schedule: schedule)
    guard let value = try await perform(.botStart, launch) else { throw HarmonyError(refusal: "Bot launch skipped") }
    return try ValueDecoder().decode(BotRecord.self, from: value)
  }

  /// Changes an Agent Bot’s timer, or clears it when the schedule is nil.
  public func scheduleBot(_ id: String, on schedule: TimerSchedule?, at: Int64) async throws {
    _ = try await perform(.botSchedule, BotSchedule(bot: id, schedule: schedule, at: at))
  }

  /// Replaces the account's code review settings (docs/REVIEW.md, Settings).
  public func saveReviewSettings(_ settings: ReviewSettingsSave) async throws {
    _ = try await perform(.reviewSettingsSave, settings)
  }

  /// Asks for a code review of a change and answers the review's id: the
  /// new one, or the running review of the same change (docs/REVIEW.md,
  /// Requesting a review).
  public func requestReview(_ request: ReviewRequest) async throws -> String {
    // `nil` means a previous session already applied the request.
    guard let answer = try await perform(.reviewRequest, request) else { return request.review }
    guard case .text(let review) = answer else { throw HarmonyError.unexpectedAnswer }
    return review
  }

  /// Saves a person's edit of the memory profile.
  public func saveMemoryDocument(_ document: MemoryDocumentSave) async throws {
    _ = try await perform(.memoryDocumentSave, document)
  }

  /// Saves a person's edit of the conversation instructions the librarian keeps.
  public func saveConversationInstructions(_ instructions: ConversationInstructionsSave) async throws {
    _ = try await perform(.conversationInstructionsSave, instructions)
  }

  /// Deletes one memory.
  public func deleteMemory(_ target: MemoryTarget) async throws {
    _ = try await perform(.memoryDelete, target)
  }

  /// Saves a person's edit of a memory page's content.
  public func saveMemoryPage(_ page: MemoryPageSave) async throws {
    _ = try await perform(.memoryPageSave, page)
  }

  /// Deletes a memory page.
  public func deleteMemoryPage(_ target: MemoryPageTarget) async throws {
    _ = try await perform(.memoryPageDelete, target)
  }

  /// Starts a sign-in with a model provider (docs/DATA.md, Model logins).
  public func startModelLogin(_ start: ModelLoginStart) async throws {
    _ = try await perform(.modelLoginStart, start)
  }

  /// Adds an NVIDIA NIM API key to the account's linked model logins.
  public func addModelLoginKey(_ key: ModelLoginKey) async throws {
    _ = try await perform(.modelLoginKey, key)
  }

  /// Asks the server to check and keep a custom endpoint; its outcome is the
  /// request's state (``modelEndpointRequest(_:)``).
  ///
  /// - Throws: ``EndpointsUnavailable`` from a server from before custom
  ///   endpoints.
  public func addModelEndpoint(_ endpoint: ModelEndpointAdd) async throws {
    do {
      _ = try await perform(.modelEndpointAdd, endpoint)
    } catch HarmonyError.refused(let reason) where reason.hasPrefix("NoSuchFunction") {
      throw EndpointsUnavailable()
    }
  }

  /// Sets or clears the context size of a custom endpoint.
  public func setModelEndpointContext(_ context: ModelEndpointContext) async throws {
    _ = try await perform(.modelEndpointContext, context)
  }

  /// Turns the light version on or off for one model of a custom endpoint.
  public func setModelEndpointLight(_ choice: ModelEndpointLight) async throws {
    _ = try await perform(.modelEndpointLight, choice)
  }

  /// Removes a custom endpoint and its key.
  public func removeModelEndpoint(_ target: ModelEndpointTarget) async throws {
    _ = try await perform(.modelEndpointRemove, target)
  }

  /// Hands a sign-in's browser callback to the server.
  public func finishModelLogin(_ finish: ModelLoginFinish) async throws {
    _ = try await perform(.modelLoginFinish, finish)
  }

  /// Removes a linked login.
  public func deleteModelLogin(_ target: ModelLoginTarget) async throws {
    _ = try await perform(.modelLoginDelete, target)
  }

  /// Sets the order rotation tries the caller's logins in.
  public func orderModelLogins(_ order: ModelLoginOrder) async throws {
    _ = try await perform(.modelLoginOrder, order)
  }

  /// Sets up a computer to run Work's tools (docs/DATA.md, Tunnel).
  public func saveTunnelDevice(_ device: TunnelDeviceSave) async throws {
    _ = try await perform(.tunnelDeviceSave, device)
  }

  /// Starts, pauses or deletes the account's Cloud computer (docs/DATA.md,
  /// Where a conversation works); the server's Cloud worker makes it so.
  public func setCloud(_ desired: CloudComputerDesire) async throws {
    _ = try await perform(.cloudSet, CloudComputerSet(desired: desired, at: Int64(Date().timeIntervalSince1970 * 1000)))
  }

  /// Puts an emoji on a message's bubble, or takes it off.
  public func saveTapback(_ tapback: MessageTapbackSave) async throws {
    _ = try await perform(.messageTapback, tapback)
  }

  /// Changes the name a computer is shown by.
  public func renameTunnelDevice(_ rename: TunnelDeviceRename) async throws {
    _ = try await perform(.tunnelDeviceRename, rename)
  }

  /// Removes a computer and its calls.
  public func deleteTunnelDevice(_ target: TunnelDeviceTarget) async throws {
    _ = try await perform(.tunnelDeviceDelete, target)
  }

  /// Owner only: forces `change.entitlement` on or off, or back to the plan.
  public func changeEntitlement(_ change: AccountEntitlementChange) async throws {
    _ = try await perform(.accountEntitlement, change)
  }

  /// Owner only: whether the owner's own limits apply.
  public func setEnforcesLimits(_ enforce: Bool) async throws {
    _ = try await perform(.accountEnforce, AccountEnforce(enforce: enforce))
  }

  /// Owner only: puts the owner on `plan`.
  public func choosePlan(_ plan: String) async throws {
    _ = try await perform(.accountPlan, AccountPlanChoice(plan: plan))
  }

  /// Adds a catalog App to the account, enabled.
  public func addApp(_ change: AppChange) async throws {
    _ = try await perform(.appAdd, change)
  }

  /// Enables or disables one of the account's Apps.
  public func enableApp(_ change: AppChange) async throws {
    _ = try await perform(.appEnable, change)
  }

  /// Makes a kept version of an App current.
  public func setAppVersion(_ change: AppChange) async throws {
    _ = try await perform(.appCurrent, change)
  }

  /// Removes an App from the account.
  public func removeApp(_ change: AppChange) async throws {
    _ = try await perform(.appRemove, change)
  }

  /// Says the agent on a computer is running.
  public func markTunnelSeen(_ seen: TunnelSeen) async throws {
    _ = try await perform(.tunnelSeen, seen)
  }

  /// Takes a queued call; nil when it is no longer queued.
  public func claimTunnelCall(_ claim: TunnelCallClaim) async throws -> TunnelCallRecord? {
    guard let answer = try await perform(.tunnelCallClaim, claim), answer != .null else {
      return nil
    }
    return try ValueDecoder().decode(TunnelCallRecord.self, from: answer)
  }

  /// Answers a running call.
  public func finishTunnelCall(_ finish: TunnelCallFinish) async throws {
    _ = try await perform(.tunnelCallFinish, finish)
  }

  /// Adds a message to a working conversation's next step; false when the
  /// conversation is idle and needs a message sent instead (docs/DATA.md,
  /// Sub-agents, Steering).
  public func steer(_ steer: SteerMessage) async throws -> Bool {
    guard let answer = try await perform(.steer, steer) else { return false }
    return answer == .bool(true)
  }

  /// Stops a running script call (docs/DATA.md, Background jobs).
  public func stopTunnelJob(_ stop: TunnelJobStop) async throws {
    _ = try await perform(.tunnelJobStop, stop)
  }

  /// Sets a running call's live output (docs/DATA.md, Background jobs).
  public func progressTunnelCall(_ progress: TunnelCallProgress) async throws {
    _ = try await perform(.tunnelCallProgress, progress)
  }

  /// Asks the librarian `request` for `conversation`'s script and answers
  /// what it answers, once a worker has (docs/DATA.md, Asking the librarian).
  ///
  /// - Throws: ``LibrarianAskError`` when the librarian fails or does not
  ///   answer within `timeout` seconds; the mutation's refusal otherwise.
  public func askLibrarian(
    _ request: String, conversation: String?, timeout: Int64, now: @Sendable () -> Int64
  ) async throws -> LibrarianAnswer {
    let ask = UUID().uuidString.lowercased()
    _ = try await perform(.librarianAsk, LibrarianAskStart(ask: ask, conversation: conversation, request: request, at: now()))
    let deadline = ContinuousClock.now + .seconds(timeout)
    return try await withThrowingTaskGroup(of: LibrarianAnswer?.self) { group in
      group.addTask {
        for try await snapshot in self.librarianAsk(ask).values {
          guard let record = snapshot else { continue }
          switch record.state {
          case .queued, .answering: continue
          case .answered: return record.answer ?? LibrarianAnswer(summary: "", mentions: [])
          case .failed:
            throw record.failure.map { LibrarianAskError.librarianReported(reason: $0) } ?? LibrarianAskError.noReasonGiven
          }
        }
        return nil
      }
      group.addTask {
        try await Task.sleep(until: deadline)
        return nil
      }
      defer { group.cancelAll() }
      guard let first = try await group.next(), let answer = first else { throw LibrarianAskError.timedOut(timeout) }
      return answer
    }
  }

  /// Forwards one HSR host request to another of the account's machines and
  /// answers the HSR answer's bytes, once that machine has run it
  /// (PLUGIN_ARCHITECTURE.md, Calls on another machine).
  ///
  /// - Parameter source: The call whose script forwards the request. The
  ///   forwarded call is made for whoever that call was made for; with nil
  ///   it is made for nobody the other machine can establish.
  /// - Throws: ``TunnelRelayError`` when the machine is offline, does not
  ///   answer within `timeout` plus 60 seconds, or answers what is not an
  ///   HSR answer; the mutation's refusal otherwise.
  public func relayToMachine(
    _ machine: String, request: Data, conversation: String?, source: String? = nil, timeout: Int64,
    now: @Sendable () -> Int64
  ) async throws -> Data {
    let call = UUID().uuidString.lowercased()
    _ = try await perform(.tunnelRelay, TunnelRelay(
      call: call, machine: machine, conversation: conversation, request: request, timeout: timeout, at: now(),
      source: source))
    return try await hostAnswer(to: call, on: machine, within: .seconds(timeout + 60))
  }

  /// Queues a listing of a folder on `device` (``folders(on:machine:in:)``).
  func listFolders(_ listing: TunnelFolderList) async throws {
    _ = try await perform(.tunnelFolders, listing)
  }

  /// Queues the call of a button in a shown list (``press(_:)``).
  func queuePress(_ press: ShownActionPress) async throws {
    _ = try await perform(.tunnelShownPress, press)
  }

  /// The answer of forwarded call `call`, once its computer finished it.
  func hostAnswer(to call: String, on machine: String, within: Duration) async throws -> Data {
    let deadline = ContinuousClock.now + within
    return try await withThrowingTaskGroup(of: Data?.self) { group in
      group.addTask {
        for try await snapshot in self.tunnelCall(call).values {
          guard let record = snapshot, record.state == .done || record.state == .cancelled else { continue }
          guard record.state == .done, let output = record.output, let bytes = Data(base64Encoded: output) else {
            throw TunnelRelayError.noAnswer(machine)
          }
          return bytes
        }
        return nil
      }
      group.addTask {
        try await Task.sleep(until: deadline)
        return nil
      }
      defer { group.cancelAll() }
      guard let first = try await group.next(), let answer = first else { throw TunnelRelayError.noAnswer(machine) }
      return answer
    }
  }

  /// Queues a Swift script on one of the caller's computers in one of its
  /// Work folders, outside any conversation; follow it with ``tunnelCall(_:)``.
  public func runScript(_ request: TunnelScriptRun) async throws {
    _ = try await perform(.tunnelScriptRun, request)
  }

  /// Renames a publisher, for every App it publishes.
  public func renamePublisher(_ rename: PublisherRename) async throws {
    _ = try await perform(.publisherRename, rename)
  }

  /// Adds and removes accounts of a publisher's members.
  public func changePublisherMembers(_ change: PublisherMembers) async throws {
    _ = try await perform(.publisherMembers, change)
  }

  /// Marks one of the caller's feedback reports resolved with a note.
  public func resolveFeedback(_ resolve: FeedbackResolve) async throws {
    _ = try await perform(.feedbackResolve, resolve)
  }

  // MARK: Plumbing

  /// Applies a mutation on the replica, sends it and waits for the server's
  /// outcome. `nil` is `.skipped`: applied in an earlier session.
  private func perform(_ name: HarmonyMutationName, _ request: some Encodable) async throws
    -> Value?
  {
    let encoded = try ValueEncoder().encode(request)
    registrations += 1
    defer { endRegistration() }
    let number: Number
    LiveSnapshots.noteWrite()
    do { number = try await replica.mutate(name: name.rawValue, arguments: encoded) } catch {
      note(error)
      throw error
    }
    let (outcomes, continuation) = AsyncStream.makeStream(
      of: SyncMutationOutcome.self, bufferingPolicy: .bufferingNewest(1))
    if let early = strayOutcomes.removeValue(forKey: number) {
      continuation.yield(early)
      continuation.finish()
    } else {
      waiters[number] = continuation
      let housekeeping = housekeeping
      continuation.onTermination = { _ in housekeeping.yield(.endWait(number)) }
    }
    await flush()
    for await outcome in outcomes {
      switch outcome {
      case .value(let value): return value
      case .failure(let reason): throw HarmonyError(refusal: reason)
      case .skipped: return nil
      }
    }
    throw CancellationError()
  }
}

extension HarmonyConnection {
  /// Starts a context export session, answering its id (docs/DATA.md,
  /// Context export). Needs the `context_export` entitlement.
  public func startRecording(now: @Sendable () -> Int64 = HarmonyConnection.millisecondsNow) async throws -> String {
    let session = UUID().uuidString.lowercased()
    guard case .text(let answer) = try await perform(.recordingStart, RecordingStart(session: session, at: now())) else {
      return session
    }
    return answer
  }

  /// Ends the account's context export session.
  public func stopRecording(now: @Sendable () -> Int64 = HarmonyConnection.millisecondsNow) async throws {
    _ = try await perform(.recordingStop, RecordingStop(at: now()))
  }

  /// The time now, in milliseconds since 1970.
  @Sendable public static func millisecondsNow() -> Int64 {
    Int64((Date().timeIntervalSince1970 * 1000).rounded())
  }
}
