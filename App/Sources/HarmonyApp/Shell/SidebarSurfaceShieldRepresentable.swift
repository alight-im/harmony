import SwiftUI

#if os(iOS)
  import UIKit

  /// The UIKit view behind ``SidebarSurfaceShieldView``: it takes every touch
  /// that lands on it and closes the sidebar on a tap.
  struct SidebarSurfaceShieldRepresentable: UIViewRepresentable {
    let close: () -> Void

    func makeUIView(context: Context) -> UIView {
      let view = UIView()
      view.backgroundColor = .clear
      view.isUserInteractionEnabled = true
      let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
      view.addGestureRecognizer(tap)
      return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
      context.coordinator.close = close
    }

    func makeCoordinator() -> Coordinator { Coordinator(close: close) }

    final class Coordinator: NSObject {
      var close: () -> Void
      init(close: @escaping () -> Void) { self.close = close }
      @objc func tapped() { close() }
    }
  }
#endif
