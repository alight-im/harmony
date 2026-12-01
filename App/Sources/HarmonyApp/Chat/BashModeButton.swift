import HarmonyClient
import SwiftUI

/// The per-conversation experimental bash-mode control (docs/BASH_MODE.md).
struct BashModeButton: View {
  let model: ConversationModel

  var body: some View {
    Button {
      model.chooseBashMode(!model.bashMode)
    } label: {
      Image(systemName: "terminal")
        .foregroundStyle(model.bashMode ? Color.primary : Color.secondary)
    }
    .accessibilityLabel(model.bashMode ? "Turn experimental bash mode off" : "Turn experimental bash mode on")
    .help("Experimental bash mode: commands run on this session's chosen computer.")
  }
}
