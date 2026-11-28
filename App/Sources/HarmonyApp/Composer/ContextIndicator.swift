import Foundation
import HarmonyCore
import SwiftUI

/// How full the conversation's context is: the last request's token count
/// against the compaction target, the point the history compacts at, with
/// the model capacity named separately (docs/DATA.md, Context).
struct ContextIndicator: View {
  let conversation: ConversationRecord?
  @State private var isPresented = false

  private var tokens: Int64? { conversation?.contextTokens }

  /// Whether `conversation` has a measured context to show: a reply has
  /// recorded its token count.
  static func isAvailable(for conversation: ConversationRecord?) -> Bool {
    conversation?.contextTokens != nil
  }
  private var limit: Int64? {
    guard let conversation else { return nil }
    // Older rows stored the compaction threshold in contextLimit. Until a
    // reply writes both values, show the model capacity and infer the target.
    guard conversation.compactionTarget != nil else {
      return Int64(AgentContextPolicy.defaultContextLimitTokens)
    }
    return conversation.contextLimit
  }
  private var compactionTarget: Int64? {
    guard let conversation else { return nil }
    return conversation.compactionTarget
      ?? Int64(AgentContextPolicy.compactAtTokens(for: conversation.modelRoute))
  }

  /// What the ring fills toward: the compaction target, where the history
  /// is summarized, or the model capacity when there is no target.
  private var scale: Int64? { compactionTarget ?? limit }

  private var fraction: Double {
    guard let tokens, let scale, scale > 0 else { return 0 }
    return min(1, Double(tokens) / Double(scale))
  }

  var body: some View {
    Button {
      isPresented = true
    } label: {
      ContextRing(fraction: fraction, lineWidth: 2.5)
        .frame(width: 18, height: 18)
        .frame(width: 38, height: 38)
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Context")
    .accessibilityValue(summary)
    .popover(isPresented: $isPresented) {
      HStack(spacing: 12) {
        ContextRing(fraction: fraction, lineWidth: 5)
          .frame(width: 44, height: 44)
        VStack(alignment: .leading, spacing: 2) {
          Text("Context")
            .font(.headline)
          Text(summary)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
      }
      .padding(20)
      .frame(width: 290)
      .presentationCompactAdaptation(.popover)
    }
  }

  private var summary: String {
    guard let tokens, let limit else {
      return "Shown after the first reply."
    }
    let percent = Int((fraction * 100).rounded())
    guard let compactionTarget else {
      return "\(Self.compact(tokens)) of \(Self.compact(limit)) tokens (\(percent)%)."
    }
    return "\(Self.compact(tokens)) of \(Self.compact(compactionTarget)) tokens (\(percent)%), when the history compacts. The model holds \(Self.compact(limit))."
  }

  /// "12.4k", "256k".
  static func compact(_ tokens: Int64) -> String {
    guard tokens >= 1_000 else { return "\(tokens)" }
    let thousands = Double(tokens) / 1_000
    return thousands >= 100 ? "\(Int(thousands.rounded()))k" : String(format: "%.1fk", thousands)
  }
}
