import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Keeps the sync connection and an in-flight reply alive across short trips
/// to the background (Control Center, the app switcher, a quick app switch)
/// instead of the app being suspended the instant it leaves the foreground.
///
/// `.background` asks iOS for background execution time; `.active` gives it
/// back. `.inactive` does nothing: the app is not suspended then.
@MainActor
final class BackgroundTime {
  #if os(iOS)
    private var identifier: UIBackgroundTaskIdentifier = .invalid
  #endif

  /// Reacts to the scene's phase.
  func handle(_ phase: ScenePhase) {
    switch phase {
    case .active: end()
    case .background: begin()
    default: break
    }
  }

  private func begin() {
    #if os(iOS)
      guard identifier == .invalid else { return }
      identifier = UIApplication.shared.beginBackgroundTask(withName: "com.harmony.sync") { [weak self] in
        // The system calls this on the main thread when the time is up.
        MainActor.assumeIsolated { self?.end() }
      }
    #endif
  }

  private func end() {
    #if os(iOS)
      guard identifier != .invalid else { return }
      UIApplication.shared.endBackgroundTask(identifier)
      identifier = .invalid
    #endif
  }
}
