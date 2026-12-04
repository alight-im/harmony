import HarmonyCore
import Observation

/// The account's code review settings and the version control systems it
/// can review, for Settings, Code Review (docs/REVIEW.md, Settings).
///
/// Run it from the view's task; it keeps its subscriptions until cancelled.
@MainActor
@Observable
public final class ReviewSettingsModel {
  /// The saved settings; nil before the account saves any.
  public private(set) var settings: ReviewSettingsRecord?
  /// The systems the account can review.
  public private(set) var systems: [VersionControlSystem] = []
  /// Whether the server has confirmed ``settings`` in this session.
  public private(set) var isSynced = false
  /// The last failure of a subscription or a save.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// Subscribes to the settings and the systems until the calling task is
  /// cancelled.
  public func run() async {
    async let settingsDone: Void = followSettings()
    async let systemsDone: Void = followSystems()
    _ = await (settingsDone, systemsDone)
  }

  /// Saves the settings.
  public func save(reviewers: [ReviewerChoice], judge: ReviewerChoice, folder: String?, at time: Int64) async {
    do {
      try await connection.saveReviewSettings(
        ReviewSettingsSave(reviewers: reviewers, judge: judge, folder: folder, at: time))
    } catch is CancellationError {
      return
    } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }

  private let liveSettings = LiveSnapshots()
  private let liveSystems = LiveSnapshots()

  private func followSettings() async {
    do {
      for try await snapshot in connection.reviewSettings() {
        liveSettings.apply(snapshot.value.map { [LiveRow($0.owner, $0.updated)] } ?? [], isSynced: snapshot.isSynced) {
          self.settings = snapshot.value
          self.isSynced = snapshot.isSynced
        }
      }
    } catch is CancellationError {
      return
    } catch {
      failure = error
    }
  }

  private func followSystems() async {
    do {
      for try await snapshot in connection.versionControlSystems() {
        liveSystems.apply(snapshot.value.map { LiveRow($0.id, $0.id) }, isSynced: snapshot.isSynced) {
          self.systems = snapshot.value
        }
      }
    } catch is CancellationError {
      return
    } catch {
      failure = error
    }
  }
}
