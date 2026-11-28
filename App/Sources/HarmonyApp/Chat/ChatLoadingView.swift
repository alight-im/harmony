import HarmonyUI
import SwiftUI

/// Shown on top of the whole page while an existing conversation has not
/// synced yet: an opaque page in the window background, black or white with
/// the appearance, and the system's spinner in the middle. Nothing that
/// could pass for content, the greeting and composer included.
struct ChatLoadingView: View {
  var body: some View {
    ProgressView()
      .controlSize(.large)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.harmonySystemBackground)
      .ignoresSafeArea(.container, edges: .bottom)
      .accessibilityLabel("Loading conversation")
  }
}
