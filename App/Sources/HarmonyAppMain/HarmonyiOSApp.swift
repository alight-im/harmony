import HarmonyApp
import SwiftUI

/// The Harmony app on iOS. xtool wraps this target in the app bundle;
/// everything it shows lives in the `HarmonyApp` library.
@main
struct HarmonyiOSApp: App {
  var body: some Scene {
    HarmonyScene()
  }
}
