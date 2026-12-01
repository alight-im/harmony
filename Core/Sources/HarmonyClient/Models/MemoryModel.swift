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

  private func watchProfile() async throws {
    for try await snapshot in connection.memoryDocument() {
      profile = snapshot.value
      isSynced = snapshot.isSynced
    }
  }

  private func watchMemories() async throws {
    for try await records in connection.memories().values { memories = records }
  }

  private func watchPages() async throws {
    for try await records in connection.memoryPages().values { pages = records }
  }

  private func watchHistory() async throws {
    for try await records in connection.memoryHistory().values { history = records }
  }

  public func dismissFailure() { failure = nil }

  // MARK: Actions

  /// Saves `document` as a hand edit of the profile. Answers whether it was saved.
  @discardableResult
  public func saveProfile(_ document: String) async -> Bool {
    await attempt { try await connection.saveMemoryDocument(MemoryDocumentSave(document: document, at: minter.now())) }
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
