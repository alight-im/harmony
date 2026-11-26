#if os(iOS)
  import SwiftUI

  /// A dark glass control floating over an add menu panel.
  struct PanelRoundButton: View {
    let symbol: String
    let action: () -> Void

    static let glass = Glass.regular.tint(.black.opacity(0.35)).interactive()

    var body: some View {
      Button(action: action) {
        Image(systemName: symbol)
          .font(.body.weight(.semibold))
          .foregroundStyle(.white)
          .frame(width: Constants.floatingButtonSize, height: Constants.floatingButtonSize)
      }
      .buttonStyle(.plain)
      .glassEffect(Self.glass, in: Circle())
    }
  }
#endif
