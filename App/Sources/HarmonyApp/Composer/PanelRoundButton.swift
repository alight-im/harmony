#if os(iOS)
  import AlightUIOutsiderUI
  import SwiftUI

  /// A dark glass control floating over an add menu panel.
  struct PanelRoundButton: View {
    let symbol: String
    let action: () -> Void

    static let surface = AlightSurface.glass(interactive: true, tint: .black.opacity(0.35))

    var body: some View {
      Button(action: action) {
        Image(systemName: symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(.white)
          .frame(width: AlightMetrics.floatingButtonSize, height: AlightMetrics.floatingButtonSize)
      }
      .buttonStyle(.plain)
      .alightSurface(Self.surface, in: Circle())
    }
  }
#endif
