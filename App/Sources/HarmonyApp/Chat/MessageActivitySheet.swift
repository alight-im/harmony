import HarmonyCore
import HarmonyUI
import SwiftUI

/// The list behind an activity row: the thought process and every tool call.
///
/// Pages are pushed by value, so a reply that keeps working (a new tool call,
/// more thinking) updates the open page instead of rebuilding the links and
/// popping back to the list.
struct MessageActivitySheet: View {
  @Environment(\.dismiss) private var dismiss
  var activity: MessageActivity
  /// Half height first, over the conversation; pulled up, full height.
  @State private var detent = PresentationDetent.medium
  @State private var path: [MessageActivityPage] = []
  /// Whether the root is the list. A lone tool call opens as the call itself,
  /// without a list of one; once more comes in, the list goes under it.
  @State private var showsList: Bool

  init(activity: MessageActivity) {
    self.activity = activity
    _showsList = State(initialValue: Self.loneCall(in: activity) == nil)
  }

  var body: some View {
    NavigationStack(path: $path) {
      Group {
        if !showsList, let call = Self.loneCall(in: activity) {
          ToolCallDetailView(call: call)
            .toolbar { doneButton }
        } else {
          list
        }
      }
      .navigationDestination(for: MessageActivityPage.self) { page in
        destination(page)
      }
    }
    .onChange(of: Self.loneCall(in: activity)?.id) { lone, _ in
      // The lone call just got company: keep the person on it, with the
      // list one step back.
      guard !showsList, let lone else { return }
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        showsList = true
        path = [.call(lone)]
      }
    }
    .animation(.smooth, value: detent)
    .presentationDetents([.medium, .large], selection: $detent)
  }

  /// The only tool call when there is nothing else to show.
  private static func loneCall(in activity: MessageActivity) -> MessagePart? {
    guard activity.thinking.isEmpty, activity.calls.count == 1 else { return nil }
    return activity.calls.first
  }

  @ViewBuilder private func destination(_ page: MessageActivityPage) -> some View {
    switch page {
    case .thinking:
      ThoughtProcessView(content: activity.thinking)
    case .call(let id):
      if let call = activity.calls.first(where: { $0.id == id }) {
        ToolCallDetailView(call: call)
      } else {
        ContentUnavailableView("This tool call is gone", systemImage: "questionmark.circle")
      }
    }
  }

  private var list: some View {
    List {
      if !activity.thinking.isEmpty {
        NavigationLink(value: MessageActivityPage.thinking) {
          label(
            title: "Thought process",
            detail: activity.thinking.prefix(160).replacingOccurrences(of: "\n", with: " "))
        }
      }
      ForEach(activity.calls) { call in
        NavigationLink(value: MessageActivityPage.call(call.id)) {
          HStack(spacing: 12) {
            if call.state == .failed {
              ToolCallIcon(status: .failed)
                .frame(width: 18, height: 18)
                .foregroundStyle(.secondary)
            }
            label(title: call.verb.past, detail: call.summary)
          }
        }
      }
    }
    .navigationTitle(activity.title)
    .sheetPage()
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar { doneButton }
  }

  private var doneButton: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button("Done") { dismiss() }
    }
  }

  private func label(title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
        .font(.subheadline.weight(.medium))
      Text(InlineMarkdown.attributed(detail))
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
    .padding(.vertical, 4)
  }
}
