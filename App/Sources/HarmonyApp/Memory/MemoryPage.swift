import HarmonyClient
import SwiftUI

/// The Memory page pushed from Settings, as pre-KLF's Settings did: the same
/// form as ``MemoryScreen`` inside the Settings navigation stack.
struct MemoryPage: View {
  @Environment(AppModel.self) private var app

  var body: some View {
    MemoryContent(model: app.memory)
      .navigationTitle("Memory")
  }
}
