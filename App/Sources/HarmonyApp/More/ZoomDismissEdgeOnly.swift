import SwiftUI

#if os(iOS)
  import UIKit

  extension View {
    /// Keeps the zoom transition's left-edge swipe-to-dismiss while disabling
    /// vertical pull-down dismissal so scrolling inside an app never pulls it down.
    func zoomDismissEdgeOnly() -> some View {
      background(ZoomDismissEdgeOnlyBridge().allowsHitTesting(false))
    }
  }

  private struct ZoomDismissEdgeOnlyBridge: UIViewControllerRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> BridgeViewController {
      let vc = BridgeViewController()
      vc.coordinator = context.coordinator
      return vc
    }

    func updateUIViewController(_ uiViewController: BridgeViewController, context: Context) {
      uiViewController.installIfNeeded()
    }

    final class BridgeViewController: UIViewController {
      weak var coordinator: Coordinator?

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        installIfNeeded()
      }

      override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        installIfNeeded()
      }

      func installIfNeeded() {
        guard let coordinator else { return }
        var current: UIViewController? = self
        while let parent = current?.parent {
          current = parent
        }
        guard let presented = current, presented.presentingViewController != nil else { return }
        coordinator.attach(to: presented)
      }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
      private var hooked: [ObjectIdentifier: WeakDelegate] = [:]

      private struct WeakDelegate {
        weak var value: (any UIGestureRecognizerDelegate)?
      }

      func attach(to presented: UIViewController) {
        let views = [presented.view, presented.view.superview].compactMap { $0 }
        for view in views {
          for recognizer in view.gestureRecognizers ?? [] {
            guard let pan = recognizer as? UIPanGestureRecognizer,
                  !(pan is UIScreenEdgePanGestureRecognizer)
            else { continue }
            let id = ObjectIdentifier(pan)
            if hooked[id] != nil { continue }
            if pan.delegate === self { continue }
            hooked[id] = WeakDelegate(value: pan.delegate)
            pan.delegate = self
          }
        }
      }

      func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view {
          let location = pan.location(in: view)
          let velocity = pan.velocity(in: view)
          let isLeftEdgeHorizontal = location.x <= 40 && velocity.x > abs(velocity.y)
          if !isLeftEdgeHorizontal {
            return false
          }
        }
        let id = ObjectIdentifier(gestureRecognizer)
        if let original = hooked[id]?.value,
           let allowed = original.gestureRecognizerShouldBegin?(gestureRecognizer)
        {
          return allowed
        }
        return true
      }

      func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
      ) -> Bool {
        let id = ObjectIdentifier(gestureRecognizer)
        return hooked[id]?.value?.gestureRecognizer?(
          gestureRecognizer, shouldRecognizeSimultaneouslyWith: otherGestureRecognizer) ?? false
      }

      func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
      ) -> Bool {
        let id = ObjectIdentifier(gestureRecognizer)
        return hooked[id]?.value?.gestureRecognizer?(
          gestureRecognizer, shouldRequireFailureOf: otherGestureRecognizer) ?? false
      }

      func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
      ) -> Bool {
        let id = ObjectIdentifier(gestureRecognizer)
        return hooked[id]?.value?.gestureRecognizer?(
          gestureRecognizer, shouldBeRequiredToFailBy: otherGestureRecognizer) ?? false
      }

      func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let id = ObjectIdentifier(gestureRecognizer)
        return hooked[id]?.value?.gestureRecognizer?(gestureRecognizer, shouldReceive: touch) ?? true
      }
    }
  }
#endif
