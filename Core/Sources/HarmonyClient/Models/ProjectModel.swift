import AlightPaperKit
import HarmonyCore
import Observation

/// One project's page: the conversations, artifacts and pages that belong
/// to it.
///
/// Run it from the view's task; it keeps the subscription until cancelled.
@MainActor
@Observable
public final class ProjectModel {
  /// The project's id.
  public let project: String
  /// What belongs to the project.
  public private(set) var items = ProjectItems()
  /// Whether the server has confirmed ``items`` in this session.
  public private(set) var isSynced = false
  /// The last failure of the subscription.
  public private(set) var failure: (any Error)?

  private let live = LiveSnapshots()
  private let connection: HarmonyConnection

  public init(project: String, connection: HarmonyConnection) {
    self.project = project
    self.connection = connection
  }

  /// The project's conversations in sections.
  public var sections: ConversationSections { ConversationSections(items.conversations) }

  /// Subscribes to the project's items until the calling task is cancelled.
  public func run() async {
    do {
      for try await snapshot in connection.items(of: project) {
        let value = snapshot.value
        var rows: [LiveRow] = value.conversations.map {
          LiveRow($0.conversation, ConversationListModel.shownVersion($0))
        }
        rows += value.artifacts.map { LiveRow($0.artifact, $0.updated) }
        rows += value.pages.map { LiveRow($0.page, $0.updated) }
        live.apply(rows, isSynced: snapshot.isSynced) {
          self.items = value
          self.isSynced = snapshot.isSynced
        }
      }
    } catch {
      failure = error
    }
  }

  public func dismissFailure() { failure = nil }
}
