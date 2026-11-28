import SwiftUI

/// The sidebar's top row: the title (search is in the sidebar's bottom
/// bar). On
/// the Mac the title is also a menu that switches the app's global mode,
/// Chat or Work, as pre-KLF's mode menu did (switching starts a new
/// conversation in that mode); on touch the tab bar picks the mode instead.
struct SidebarHeaderView: View {
  var onSwitch: () -> Void
  @Environment(AppModel.self) private var app
  /// Between `.title` (28) and `.largeTitle` (34), scaling with Dynamic
  /// Type: a name that holds its own in the wide sidebar.
  @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 30

  var body: some View {
    HStack(spacing: 8) {
      if Platform.isTouchDevice {
        Text("HarmonyAI")
          .font(.system(size: titleSize, weight: .bold, design: .serif))
          .lineLimit(1)
      } else {
        modeMenu
      }
      Spacer(minLength: 8)
    }
    .frame(minHeight: 44)
  }

  private var modeMenu: some View {
    Menu {
      Picker("Mode", selection: mode) {
        Label("Chat", systemImage: "bubble.left.and.bubble.right").tag(AppMode.chat)
        Label("Work", systemImage: "hammer").tag(AppMode.work)
      }
      .pickerStyle(.inline)
    } label: {
      HStack(spacing: 6) {
        Text(app.mode == .work ? "Harmony Work" : "HarmonyAI")
          .font(.system(size: titleSize, weight: .bold, design: .serif))
          .lineLimit(1)
        Image(systemName: "chevron.down")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(.secondary)
      }
      .foregroundStyle(.primary)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .accessibilityLabel("HarmonyAI, \(app.mode == .work ? "Work" : "Chat") mode")
  }

  private var mode: Binding<AppMode> {
    Binding(get: { app.mode }) { picked in
      guard picked != app.mode else { return }
      app.mode = picked
      onSwitch()
    }
  }
}
