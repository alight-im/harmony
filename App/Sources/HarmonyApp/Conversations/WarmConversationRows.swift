import HarmonyCore
import HarmonyClient
import SwiftUI

extension EnvironmentValues {
  /// The conversation ids of the chat list around a row, in its order: a
  /// row on screen keeps its neighbors warm too, so scrolling never waits.
  @Entry var warmConversationOrder: [String] = []
}

extension View {
  /// Keeps `conversation` (and its neighbors in ``warmConversationOrder``)
  /// fetched and in memory while this row is on screen, so opening it shows
  /// it at once. Every row a chat list shows uses it: the sidebar, Work,
  /// Search, a project.
  func warmsConversation(_ conversation: String?) -> some View {
    modifier(WarmConversationRow(conversation: conversation))
  }

  /// The order of the chat list these rows are in.
  func warmConversationOrder(_ conversations: [String]) -> some View {
    environment(\.warmConversationOrder, conversations)
  }
}

private struct WarmConversationRow: ViewModifier {
  let conversation: String?
  @Environment(AppModel.self) private var app
  @Environment(\.warmConversationOrder) private var order
  @State private var held: [String] = []

  /// How many rows on either side of one on screen stay warm.
  static let buffer = 2

  func body(content: Content) -> some View {
    content
      .onAppear {
        guard let conversation else { return }
        guard held.isEmpty else { return }
        held = neighbors(of: conversation)
        app.list.hold(held)
      }
      .onDisappear {
        app.list.release(held)
        held = []
      }
  }

  private func neighbors(of conversation: String) -> [String] {
    guard let index = order.firstIndex(of: conversation) else { return [conversation] }
    return Array(order[max(0, index - Self.buffer)...min(order.count - 1, index + Self.buffer)])
  }
}
