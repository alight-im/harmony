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
  private let connection: HarmonyConnection
  private let minter: Minter

  public init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
  }

  /// The favorite models, in the order the user keeps them.
  public var favorites: [FavoriteModel] { preferences?.favorites ?? [] }
  /// The model new conversations start with.
  public var homeModel: ModelRoute? { preferences?.homeModel }
  /// The thinking level new conversations start with.
  public var homeThinking: String? { preferences?.homeThinking }

  /// Subscribes to the preferences until the calling task is cancelled.
  public func run() async {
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

  /// Saves the stored preferences changed by `edit`. Before the server has
  /// confirmed them once it waits for that, so a save never overwrites what
  /// it has not seen, and a choice made at launch is not lost.
  public func update(_ edit: (inout PreferencesSave) -> Void) async {
    await waitForSync()
    guard hasSynced, let current = preferences else { return }
    var save = PreferencesSave(
      homeModel: current.homeModel, homeThinking: current.homeThinking, favorites: current.favorites,
      titleModel: current.titleModel, titleFallbackModel: current.titleFallbackModel,
      memoryModel: current.memoryModel, profile: current.profile, personality: current.personality, at: minter.now(),
      loginAffinity: current.loginAffinity
    )
    edit(&save)
    do { try await connection.savePreferences(save) } catch is CancellationError { return } catch { failure = error }
  }
}
