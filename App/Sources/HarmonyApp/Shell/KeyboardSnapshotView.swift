#if os(iOS)
  import SwiftUI
  import UIKit

  /// Draws a held keyboard's snapshot, sized to the keyboard. Placed inside
  /// the main surface, so it slides and scales with the page while the
  /// sidebar opens.
  struct KeyboardSnapshotView: UIViewRepresentable {
    let facade: KeyboardFacade

    func makeUIView(context: Context) -> KeyboardSnapshotHostView {
      KeyboardSnapshotHostView(facade: facade)
    }

    func updateUIView(_ view: KeyboardSnapshotHostView, context: Context) {}
  }
#endif
