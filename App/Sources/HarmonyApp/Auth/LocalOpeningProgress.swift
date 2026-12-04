import AlightUIOutsiderUI
import SwiftUI

/// Fast local opens never flash a launch screen or a sign-in form.
struct LocalOpeningProgress: View {
  @State private var visible = false

  var body: some View {
    ZStack {
      if visible {
        ProgressView().tint(Color.primary).accessibilityLabel("Opening Harmony")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .alightSurface(.page)
    .task {
      do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
      visible = true
    }
  }
}
