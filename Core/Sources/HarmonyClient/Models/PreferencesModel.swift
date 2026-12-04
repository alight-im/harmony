import Foundation
import HarmonyCore
import Observation

/// The caller's preferences: favorite models, the default model and the
/// profile text.
@MainActor
@Observable
public final class PreferencesModel {
  /// The stored preferences, or the defaults; `nil` until the first result.
  public private(set) var preferences: PreferencesRecord?
  /// Whether the server has confirmed ``preferences`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription or an action.
  public private(set) var failure: (any Error)?

  /// Whether the server has confirmed the preferences at least once; until
  /// then ``update(_:)`` does nothing, since the local value may be the defaults.
  private var hasSynced = false
  /// Saves waiting for the first confirmed preferences, woken once it comes.
  private var syncWaiters: [UUID: AsyncStream<Void>.Continuation] = [:]
  /// The preferences this model last saved, until the subscription shows
  /// them or something newer: the next edit builds on them, so two quick
  /// edits never undo each other.
  private var lastSaved: PreferencesRecord?
  /// Edits waiting to be saved, in the order they were made (``update(_:)``).
  private let pendingEdits: AsyncStream<PendingEdit>
  private let editQueue: AsyncStream<PendingEdit>.Continuation
  private let connection: HarmonyConnection
  private let minter: Minter

  public init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
    (pendingEdits, editQueue) = AsyncStream.makeStream(of: PendingEdit.self)
  }

  /// Restores the selected owner's appearance and navigation before the
  /// first frame. Editing still waits for confirmed preferences.
  public func loadLocalPreferences(owner: String) async {
    do {
      guard let saved = try await connection.preferences().localValue(),
            saved.owner == owner, preferences == nil else { return }
      preferences = saved
    } catch {
      failure = error
    }
  }

  /// The favorite models, in the order the user keeps them.
  public var favorites: [FavoriteModel] { preferences?.favorites ?? [] }
  /// The model new conversations start with.
  public var homeModel: ModelRoute? { preferences?.homeModel }
  /// The thinking level new conversations start with.
  public var homeThinking: String? { preferences?.homeThinking }

  /// Subscribes to the preferences and saves edits until the calling task
  /// is cancelled.
  public func run() async {
    await withTaskGroup { group in
      group.addTask { await self.subscribe() }
      group.addTask { await self.saveEdits() }
    }
  }

  /// Follows the stored preferences.
  private func subscribe() async {
    do {
      for try await snapshot in connection.preferences() {
        preferences = snapshot.value
        isSynced = snapshot.isSynced
        hasSynced = hasSynced || snapshot.isSynced
        if hasSynced {
          for waiter in syncWaiters.values { waiter.finish() }
          syncWaiters.removeAll()
        }
      }
    } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }

  /// Returns once the server has confirmed the preferences, or when the
  /// calling task is cancelled.
  private func waitForSync() async {
    guard !hasSynced else { return }
    let (synced, waiter) = AsyncStream.makeStream(of: Void.self)
    let id = UUID()
    syncWaiters[id] = waiter
    defer { syncWaiters[id] = nil }
    for await _ in synced {}
  }

  /// Whether `route` with `thinking` is a favorite.
  public func isFavorite(_ route: ModelRoute, thinking: String? = nil) -> Bool {
    favorites.contains { $0.route.v2 == route.v2 && $0.thinking == thinking }
  }

  /// Adds the favorite, or removes it when `route` with `thinking` already is one.
  public func toggleFavorite(_ route: ModelRoute, thinking: String? = nil, subtitle: String? = nil) async {
    await update { save in
      if let index = save.favorites.firstIndex(where: { $0.route.v2 == route.v2 && $0.thinking == thinking }) {
        save.favorites.remove(at: index)
      } else {
        save.favorites.append(FavoriteModel(route: route, thinking: thinking, subtitle: subtitle))
      }
    }
  }

  /// Sets the model and thinking level new conversations start with.
  public func setHome(_ route: ModelRoute?, thinking: String? = nil) async {
    await update { save in
      save.homeModel = route
      save.homeThinking = thinking
    }
  }

  /// Sets the profile text.
  public func setProfile(_ profile: String) async {
    await update { $0.profile = profile }
  }

  /// The voice Harmony speaks in (docs/DATA.md, Personality).
  public var personality: Personality { preferences?.personality ?? .standard }

  /// Sets the personality; the server rewrites memory into its voice.
  public func setPersonality(_ personality: Personality) async {
    await update { $0.personality = personality }
  }

  /// The account's picture: a file id in its file store, or nil.
  public var avatar: String? { preferences?.avatar }

  /// Sets the account's picture to the stored file `file`, or removes it.
  public func setAvatar(_ file: String?) async {
    await update { $0.avatar = file ?? "" }
  }

  /// Keeps `provider`'s conversations on the login they started on, or lets
  /// them move to the next login when one runs out (docs/DATA.md, Model
  /// logins).
  public func setKeepsConversations(_ keeps: Bool, on provider: ModelLoginProvider) async {
    await update { save in
      var providers = save.loginAffinity ?? ModelLoginProvider.allCases.filter(\.keepsConversationsByDefault)
      providers.removeAll { $0 == provider }
      if keeps { providers.append(provider) }
      save.loginAffinity = ModelLoginProvider.allCases.filter(providers.contains)
    }
  }

  /// Saves the stored preferences changed by `edit`, and returns once it is
  /// saved or failed (``failure``).
  ///
  /// The edit is queued and saved by ``run()``, not by the caller's task: a
  /// caller cancelled while it waits (a sheet dismissed, a view gone) stops
  /// waiting, and the edit is still saved. Edits are saved one at a time, in
  /// order, each on the newest preferences known, the previous edit's
  /// included. Before the server has confirmed the preferences once, saving
  /// waits for that, so a save never overwrites what it has not seen.
  public func update(_ edit: @escaping @Sendable (inout PreferencesSave) -> Void) async {
    let (done, finished) = AsyncStream.makeStream(of: Void.self)
    editQueue.yield(PendingEdit(edit: edit, done: finished))
    for await _ in done {}
  }

  /// One edit waiting in ``pendingEdits``, and the stream its caller waits on.
  private struct PendingEdit: Sendable {
    let edit: @Sendable (inout PreferencesSave) -> Void
    let done: AsyncStream<Void>.Continuation
  }

  /// Saves queued edits one at a time until the calling task is cancelled.
  private func saveEdits() async {
    for await pending in pendingEdits {
      await save(pending.edit)
      pending.done.finish()
    }
  }

  /// The newest preferences known: the stored ones, or the last saved when
  /// the subscription has not shown them yet.
  private var newest: PreferencesRecord? {
    guard let lastSaved else { return preferences }
    guard let preferences, preferences.updated >= lastSaved.updated else { return lastSaved }
    return preferences
  }

  /// Saves the newest preferences changed by `edit`.
  private func save(_ edit: (inout PreferencesSave) -> Void) async {
    await waitForSync()
    guard hasSynced, let current = newest else { return }
    var save = PreferencesSave(keeping: current, at: minter.now())
    edit(&save)
    do {
      try await connection.savePreferences(save)
      lastSaved = PreferencesRecord(
        owner: current.owner, homeModel: save.homeModel, homeThinking: save.homeThinking, favorites: save.favorites,
        titleModel: save.titleModel, fallbackModel: save.fallbackModel, backgroundModel: save.backgroundModel,
        profile: save.profile, personality: save.personality ?? current.personality, updated: save.at,
        loginAffinity: save.loginAffinity, avatar: save.avatar.map { $0.isEmpty ? nil : $0 } ?? current.avatar,
        autoSyncWorkspaces: save.autoSyncWorkspaces ?? current.autoSyncWorkspaces,
        navigationLayout: save.navigationLayout ?? current.navigationLayout,
        workPlace: save.workPlace ?? current.workPlace,
        subagentMounts: save.subagentMounts ?? current.subagentMounts,
        pinnedFolded: save.pinnedFolded ?? current.pinnedFolded)
    } catch is CancellationError {
      return
    } catch {
      failure = error
    }
  }
}
