import HarmonyCore
import Observation

/// The folders Work conversations can act in.
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class WorkFoldersModel {
  /// Every folder, whichever computer it is on.
  public private(set) var folders: [WorkFolderRecord] = []
  /// Whether the server has confirmed ``folders`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription or an action.
  public private(set) var failure: (any Error)?

  private let connection: HarmonyConnection
  private let minter: Minter

  public init(connection: HarmonyConnection, minter: Minter = .system) {
    self.connection = connection
    self.minter = minter
  }

  /// The folders on `device`; `nil` is the server itself.
  public func folders(on device: String?) -> [WorkFolderRecord] {
    folders.filter { $0.device == device }
  }

  private let live = LiveSnapshots()

  /// Subscribes to the folders until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.workFolders() {
        live.apply(snapshot.value.map { LiveRow($0.folder, $0.path) }, isSynced: snapshot.isSynced) {
          self.folders = snapshot.value
          self.isSynced = snapshot.isSynced
        }
      }
    } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }

  /// Remembers `path` on `device` (`nil` for the server) and answers the new folder's id.
  @discardableResult
  public func add(path: String, device: String? = nil) async -> String? {
    if let existing = folders.first(where: { $0.path == path && $0.device == device }) { return existing.folder }
    let id = minter.id()
    do {
      try await connection.saveWorkFolder(WorkFolderSave(folder: id, path: path, device: device))
      return id
    } catch is CancellationError {
      return nil
    } catch {
      failure = error
      return nil
    }
  }

  /// Forgets `folder`.
  public func remove(_ folder: WorkFolderRecord) async {
    do { try await connection.deleteWorkFolder(WorkFolderTarget(folder: folder.folder)) } catch is CancellationError { return } catch { failure = error }
  }
}
