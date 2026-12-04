import HarmonyCore
import Observation

/// What Harmony remembers about the person: the profile document, the facts it
/// was built from, the detail pages and the trail of edits.
///
/// Run it from the view's task; it keeps the subscriptions until cancelled.
/// The memory engine that writes memories, rebuilds the profile and runs the
/// backfill is not part of the apps' data layer; a person can edit the
/// profile and the pages and delete memories and pages.
@MainActor
@Observable
public final class MemoryModel {
  /// The profile document and the backfill state, or `nil` while there is none.
  public private(set) var profile: MemoryDocumentRecord?
  /// The facts, newest first.
  public private(set) var memories: [MemoryRecord] = []
  /// The detail pages.
  public private(set) var pages: [MemoryPageRecord] = []
  /// The edit trail, newest first.
  public private(set) var history: [MemoryHistoryRecord] = []
  /// Whether the server has confirmed the profile in this session.
  public private(set) var isSynced = false
  /// The last failure of a subscription or an action.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection
  private let minter: Minter

  public init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
  }

  /// The profile as Markdown; empty while there is none.
  public var document: String { profile?.document ?? "" }
  /// How the person wants to be talked to, as the librarian learned it.
  public var conversationInstructions: String { profile?.conversationInstructions ?? "" }
  /// The state of the backfill over past conversations, if one ran.
  public var backfill: MemoryBackfill? { profile?.backfill }

  /// Subscribes to everything memory until the calling task is cancelled.
  public func run() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask { await self.watch { try await self.watchProfile() } }
      group.addTask { await self.watch { try await self.watchMemories() } }
      group.addTask { await self.watch { try await self.watchPages() } }
      group.addTask { await self.watch { try await self.watchHistory() } }
      await group.waitForAll()
    }
  }

  private func watch(_ subscription: () async throws -> Void) async {
    do { try await subscription() } catch is CancellationError { return } catch { failure = error }
  }

  private let liveProfile = LiveSnapshots()
  private let liveMemories = LiveSnapshots()
  private let livePages = LiveSnapshots()
  private let liveHistory = LiveSnapshots()
  private func watchProfile() async throws {
    for try await snapshot in connection.memoryDocument() {
      let rows = snapshot.value.map { [LiveRow($0.document, $0.version)] } ?? []
      liveProfile.apply(rows, isSynced: snapshot.isSynced) {
        self.profile = snapshot.value
        self.isSynced = snapshot.isSynced
      }
    }
  }

  private func watchMemories() async throws {
    for try await snapshot in connection.memories() {
      liveMemories.apply(snapshot.value.map { LiveRow($0.memory, $0.text) }, isSynced: snapshot.isSynced) {
        self.memories = snapshot.value
      }
    }
  }

  private func watchPages() async throws {
    for try await snapshot in connection.memoryPages() {
      // The Bot's list leads.
      let sorted = snapshot.value.filter(\.isBotList) + snapshot.value.filter { !$0.isBotList }
      livePages.apply(sorted.map { LiveRow($0.page, $0.updated) }, isSynced: snapshot.isSynced) { self.pages = sorted }
    }
  }

  private func watchHistory() async throws {
    for try await snapshot in connection.memoryHistory() {
      liveHistory.apply(snapshot.value.map { LiveRow($0.entry, $0.at) }, isSynced: snapshot.isSynced) {
        self.history = snapshot.value
      }
    }
  }

  public func dismissFailure() { failure = nil }

  // MARK: Actions

  /// Saves `document` as a hand edit of the profile. Answers whether it was saved.
  @discardableResult
  public func saveProfile(_ document: String) async -> Bool {
    await attempt { try await connection.saveMemoryDocument(MemoryDocumentSave(document: document, at: minter.now())) }
  }

  /// Saves `instructions` as a hand edit of what the librarian learned about
  /// how to talk with the person. Answers whether it was saved.
  @discardableResult
  public func saveConversationInstructions(_ instructions: String) async -> Bool {
    await attempt {
      try await connection.saveConversationInstructions(
        ConversationInstructionsSave(instructions: instructions, at: minter.now()))
    }
  }

  /// Deletes `memory`.
  public func delete(_ memory: MemoryRecord) async {
    _ = await attempt { try await connection.deleteMemory(MemoryTarget(memory: memory.memory)) }
  }

  /// Saves `content` as the content of `page`. Answers whether it was saved.
  @discardableResult
  public func save(content: String, of page: MemoryPageRecord) async -> Bool {
    await attempt { try await connection.saveMemoryPage(MemoryPageSave(page: page.page, content: content, at: minter.now())) }
  }

  /// Deletes `page`. Answers whether it was deleted.
  @discardableResult
  public func delete(_ page: MemoryPageRecord) async -> Bool {
    await attempt { try await connection.deleteMemoryPage(MemoryPageTarget(page: page.page, at: minter.now())) }
  }

  private func attempt(_ action: () async throws -> Void) async -> Bool {
    do {
      try await action()
      return true
    } catch is CancellationError {
      return false
    } catch {
      failure = error
      return false
    }
  }
}
