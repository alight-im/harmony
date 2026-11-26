import Foundation
import HSRAppPackage

/// An App's UI as this device runs it: the modules of its downloaded `.hsr`
/// (``AppDownloads``).
struct WasmApp: Identifiable, Sendable {
  let id: String
  let name: String
  /// The phone (or desktop) UI module.
  let module: Data
  /// The Helper the UI and the HSR plugin share, when the App has one.
  let helper: Data?

  /// The UI of `package`, or nil when it has none for this device.
  init?(_ package: HSRAppPackage) {
    #if os(macOS)
      guard let module = package.ui?.desktop ?? package.ui?.phone else { return nil }
    #else
      guard let module = package.ui?.phone ?? package.ui?.desktop else { return nil }
    #endif
    id = package.id
    name = package.name
    self.module = module
    helper = package.helper
  }
}
