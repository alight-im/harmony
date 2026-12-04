import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The open-sidebar mark every page shows: two rounded lines, the lower one
/// shorter, both flush left, scaled with the body text size. While any chat
/// is unread or still answering, a small accent dot rides at its upper-right,
/// the quiet activity cue used by the reference shell.
///
/// It is an `Image` drawn in code rather than a stack of shapes: a toolbar's
/// glass button renders images like the symbols beside it, in full primary
/// color, but draws plain shapes in its dimmed vibrant style, which reads as
/// gray.
struct SidebarGlyph: View {
  @ScaledMetric(relativeTo: .body) private var width: CGFloat = 18
  @ScaledMetric(relativeTo: .body) private var shortWidth: CGFloat = 11
  @ScaledMetric(relativeTo: .body) private var thickness: CGFloat = 2
  @ScaledMetric(relativeTo: .body) private var gap: CGFloat = 5
  @Environment(AppModel.self) private var app

  private var showsActivity: Bool {
    if let temporary = app.temporaryConversation, temporary.runState != .idle { return true }
    return app.list.conversations.contains { $0.unread || $0.runState != .idle }
  }

  var body: some View {
    let height = thickness * 2 + gap
    let width = width, shortWidth = shortWidth, thickness = thickness, gap = gap
    Image(size: CGSize(width: width, height: height), label: Text("Open sidebar")) { context in
      let long = CGRect(x: 0, y: 0, width: width, height: thickness)
      let short = CGRect(x: 0, y: thickness + gap, width: shortWidth, height: thickness)
      context.fill(Capsule().path(in: long), with: .color(.black))
      context.fill(Capsule().path(in: short), with: .color(.black))
    }
    .renderingMode(.template)
    .foregroundStyle(Color.primary)
    .overlay(alignment: .topTrailing) {
      if showsActivity {
        Circle()
          .fill(Color.alightAccent)
          .frame(width: 8, height: 8)
          .offset(x: 5, y: -3)
          .transition(.scale.combined(with: .opacity))
      }
    }
    .animation(.snappy(duration: 0.2), value: showsActivity)
    .accessibilityHidden(true)
  }
}
