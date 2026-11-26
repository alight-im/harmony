import Foundation
import HarmonyApp
import SwiftUI

/// The Harmony app. Everything it shows lives in the `HarmonyApp` library.
@main
struct HarmonyApp: App {
  init() {
    // Production's store still uses legacy numeric keys while its migration is
    // pending. Match it before any replica or sync state opens.
    precondition(setenv("KWIFTDB_TEMPORARY_LEGACY_NUMBER_KEYS", "1", 1) == 0, "could not enable legacy numeric keys")
  }

  var body: some Scene {
    HarmonyScene()
  }
}
