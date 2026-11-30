import HarmonyCore
import SwiftUI

/// The whole of one or more events, opened from their row: a lone event
/// opens as itself; several are a list, each opening as itself
/// (docs/DATA.md, Conversation events).
struct ConversationEventSheet: View {
  var events: [ConversationEvent]
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Group {
        if events.count == 1, let event = events.first {
          ConversationEventDetail(event: event)
        } else {
          List(events) { event in
            NavigationLink {
              ConversationEventDetail(event: event)
            } label: {
              VStack(alignment: .leading, spacing: 4) {
                Label(ConversationEventRow.title(of: [event]), systemImage: ConversationEventRow.symbol(for: event.kind))
                  .font(.headline)
                Text(event.text)
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
                  .lineLimit(2)
              }
            }
          }
          .navigationTitle(ConversationEventRow.title(of: events))
          #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
          #endif
        }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
  }
}

/// One event whole: what it is, when, and its text, selectable.
private struct ConversationEventDetail: View {
  var event: ConversationEvent

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text(Date(timeIntervalSince1970: Double(event.at) / 1000), format: .dateTime.hour().minute().second())
          .font(.footnote)
          .foregroundStyle(.secondary)
        Text(verbatim: event.text)
          .font(.callout.monospaced())
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding()
    }
    .navigationTitle(ConversationEventRow.title(of: [event]))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
