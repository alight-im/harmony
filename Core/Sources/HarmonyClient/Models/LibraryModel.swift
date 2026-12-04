import HarmonyCore
import Observation

/// The Library: every file the account stored and every artifact.
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class LibraryModel {
  /// The files, newest first.
  public private(set) var files: [FileRecord] = []
  /// The artifacts, most recently updated first.
  public private(set) var artifacts: [ArtifactRecord] = []
  /// Whether the server has confirmed ``files`` in this session; false is
  /// "not synced yet" (or offline), not "no files".
  public private(set) var isSynced = false
  /// The last failure of the subscription.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// Subscribes to the files and artifacts until the calling task is cancelled.
  public func run() async {
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await self.watchFiles() }
        group.addTask { try await self.watchArtifacts() }
        try await group.waitForAll()
      }
    } catch {
      failure = error
    }
  }

  private let liveFiles = LiveSnapshots()
  private let liveArtifacts = LiveSnapshots()
  private func watchFiles() async throws {
    for try await snapshot in connection.files() {
      liveFiles.apply(snapshot.value.map { LiveRow($0.file, $0.filename) }, isSynced: snapshot.isSynced) {
        self.files = snapshot.value
        self.isSynced = snapshot.isSynced
      }
    }
  }

  private func watchArtifacts() async throws {
    for try await snapshot in connection.artifacts() {
      liveArtifacts.apply(snapshot.value.map { LiveRow($0.artifact, $0.updated) }, isSynced: snapshot.isSynced) {
        self.artifacts = snapshot.value
      }
    }
  }

  public func dismissFailure() { failure = nil }
}
