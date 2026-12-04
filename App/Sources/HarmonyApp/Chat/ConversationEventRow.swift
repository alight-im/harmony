import HarmonyCore
import SwiftUI

/// The small row an event, or several that arrived together, takes in the
/// conversation ("Sub-agent report landed"): its own row, never part of an
/// activity row, and opening ``ConversationEventSheet`` (docs/DATA.md,
/// Conversation events).
struct ConversationEventRow: View {
  var events: [ConversationEvent]
  @State private var isShowingSheet = false

  var body: some View {
    Button { isShowingSheet = true } label: {
      HStack(spacing: 6) {
        Image(systemName: hasFailure ? "exclamationmark.triangle" : Self.symbol(for: events.first?.kind))
          .font(.footnote.weight(.semibold))
          .foregroundStyle(hasFailure ? AnyShapeStyle(.orange) : AnyShapeStyle(.tertiary))
          .frame(width: 18)
        Text(Self.title(of: events))
          .foregroundStyle(.secondary)
        Image(systemName: "chevron.right")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.tertiary)
        Spacer(minLength: 0)
      }
      .font(.subheadline.weight(.medium))
      .lineLimit(1)
      .padding(.vertical, 9)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityHint("Shows the whole of it")
    .sheet(isPresented: $isShowingSheet) { ConversationEventSheet(events: events) }
  }

  private var hasFailure: Bool { events.contains(where: \.isFailure) }

  /// "Sub-agent report landed", "2 sub-agent reports landed", "3 events".
  static func title(of events: [ConversationEvent]) -> String {
    guard let first = events.first else { return "" }
    if events.allSatisfy({ $0.kind == .workspaceSync }), events.contains(where: \.isFailure) {
      return "Workspace sync failed"
    }
    guard events.count > 1 else { return first.kind.title }
    guard events.allSatisfy({ $0.kind == first.kind }) else { return "\(events.count) events" }
    switch first.kind {
    case .subagentReport: return "\(events.count) sub-agent reports landed"
    case .monitorOutput: return "Monitor output"
    case .monitorEnded: return "\(events.count) monitors ended"
    case .workspaceSync: return "Workspace synced"
    case .checkIn: return "Checked in"
    case .message: return "\(events.count) messages"
    }
  }

  static func symbol(for kind: ConversationEventKind?) -> String {
    switch kind {
    case .subagentReport: "person.crop.circle.badge.checkmark"
    case .monitorOutput: "waveform.path.ecg"
    case .monitorEnded: "flag.checkered"
    case .workspaceSync: "arrow.triangle.2.circlepath"
    case .checkIn: "clock"
    case .message, nil: "text.bubble"
    }
  }
}
