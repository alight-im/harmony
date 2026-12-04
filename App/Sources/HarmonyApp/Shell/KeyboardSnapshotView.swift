#if os(iOS)
  import SwiftUI
  import UIKit

  /// Draws a held keyboard's snapshot, sized to the keyboard. Placed inside
  /// the main surface, so it slides and scales with the page while the
  /// sidebar opens.
  struct KeyboardLeadingLayer: UIViewRepresentable {
    let snapshot: UIView

    func makeUIView(context: Context) -> UIView {
      let container = UIView(frame: snapshot.bounds)
      snapshot.frame = container.bounds
      snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      container.addSubview(snapshot)
      return container
    }

    func updateUIView(_ view: UIView, context: Context) {}
  }

  struct KeyboardSnapshotView: UIViewRepresentable {
    let facade: KeyboardFacade

    func makeUIView(context: Context) -> KeyboardSnapshotHostView {
      KeyboardSnapshotHostView(facade: facade)
    }

    func updateUIView(_ view: KeyboardSnapshotHostView, context: Context) {}
  }
#endif
