import HarmonyCore
import HarmonyClient
import HarmonyUI
import SwiftUI

/// Shown on top of the whole page while an existing conversation has
/// nothing to show yet: an opaque page in the window background, black or
/// white with the appearance. Nothing that could pass for content, the
/// greeting and composer included. Most conversations open from the warm
/// copy and never show it; the spinner only appears when the wait is long
/// enough to notice.
struct ChatLoadingView: View {
  @State private var showsSpinner = false

  var body: some View {
    ProgressView()
      .controlSize(.large)
      .opacity(showsSpinner ? 1 : 0)
      .animation(.easeIn(duration: 0.2), value: showsSpinner)
      .task {
        do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
        showsSpinner = true
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color.harmonySystemBackground)
      .ignoresSafeArea(.container, edges: .bottom)
      .accessibilityLabel("Loading conversation")
  }
}
