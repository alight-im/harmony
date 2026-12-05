import Foundation
import HarmonyCore
import Observation

/// The Library: the files the account stored, a page at a time, and every
/// artifact.
///
/// Nothing is subscribed until the Library shows: its screen runs
/// ``watchFiles(_:)`` for the page it shows, asking again with a larger
/// limit as the person scrolls, and ``watchArtifacts()``.
@MainActor
@Observable
public final class LibraryModel {
  /// How many files the first page holds, and each scroll adds.
  public static let pageSize = 60

  /// The files page shown last: what was asked, the files, newest first,
  /// and whether more match.
  public private(set) var page: Page?
  /// The artifacts, most recently updated first.
  public private(set) var artifacts: [ArtifactRecord] = []
  /// Whether the server has confirmed ``artifacts`` in this session.
  public private(set) var artifactsSynced = false
  /// The last failure of a subscription.
  public private(set) var failure: (any Error)?

  /// One page of files and the query it answers.
  public struct Page: Sendable, Equatable {
    public var query: FilesQuery
    public var files: [FileRecord]
    /// Whether more files match than the page holds.
    public var more: Bool
    /// Whether the server has confirmed the page; false is "not synced yet"
    /// (or offline), not "no files".
    public var isSynced: Bool

    /// Whether it shows what `query` asks, at any length: the same kind
    /// and search. A longer page of the same files keeps showing this one
    /// until it arrives.
    public func answers(_ query: FilesQuery) -> Bool {
      self.query.kind == query.kind && TextSearchKey(self.query.search) == TextSearchKey(query.search)
    }
  }

  private let connection: HarmonyConnection

  public init(connection: HarmonyConnection) {
    self.connection = connection
  }

  /// Keeps the page `query` asks for until the calling task is cancelled,
  /// as a screen's `.task(id:)` does when the page it wants changes.
  public func watchFiles(_ query: FilesQuery) async {
    let live = LiveSnapshots()
    do {
      for try await snapshot in connection.files(query) {
        let files = snapshot.value.files
        live.apply(files.map { LiveRow($0.file, $0.filename) }, isSynced: snapshot.isSynced) {
          self.page = Page(query: query, files: files, more: snapshot.value.more, isSynced: snapshot.isSynced)
          self.failure = nil
        }
      }
    } catch is CancellationError {
      // The screen asked for another page or closed.
      return
    } catch {
      failure = error
    }
  }

  /// Keeps the artifacts until the calling task is cancelled.
  public func watchArtifacts() async {
    let live = LiveSnapshots()
    do {
      for try await snapshot in connection.artifacts() {
        live.apply(snapshot.value.map { LiveRow($0.artifact, $0.updated) }, isSynced: snapshot.isSynced) {
          self.artifacts = snapshot.value
          self.artifactsSynced = snapshot.isSynced
        }
      }
    } catch is CancellationError {
      // The Library closed.
      return
    } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }
}

/// A search as a page compares it: blank and absent are the same.
private struct TextSearchKey: Equatable {
  let text: String
  init(_ search: String?) { text = (search ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
}
