import HarmonyApp
import SwiftUI

/// The Harmony app on iOS. Alight Build links this target into the app's
/// executable;
/// everything it shows lives in the `HarmonyApp` library.
@main
struct HarmonyiOSApp: App {
  var body: some Scene {
    HarmonyScene()
  }
}
