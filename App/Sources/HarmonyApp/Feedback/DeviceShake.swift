import HarmonyCore
import HarmonyClient
#if os(iOS)
  import UIKit

  extension Notification.Name {
    /// The person shook the device: the feedback sheet opens.
    static let deviceDidShake = Notification.Name("HarmonyDeviceDidShake")
  }

  extension UIWindow {
    // The shake reaches the key window when nothing focused handles it.
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
      if motion == .motionShake {
        NotificationCenter.default.post(name: .deviceDidShake, object: self)
      }
      super.motionEnded(motion, with: event)
    }

    /// What the window shows now, as the person sees it.
    func snapshot() -> UIImage {
      UIGraphicsImageRenderer(bounds: bounds).image { _ in
        drawHierarchy(in: bounds, afterScreenUpdates: false)
      }
    }
  }
#endif
