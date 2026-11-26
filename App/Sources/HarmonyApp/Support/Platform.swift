import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Which kind of device the app runs on.
enum Platform {
  /// Whether this is the Mac app.
  static var isMac: Bool {
    #if os(macOS)
      true
    #else
      false
    #endif
  }

  /// Whether this is an iPhone (as opposed to an iPad or a Mac).
  @MainActor
  static var isPhone: Bool {
    #if os(iOS)
      UIDevice.current.userInterfaceIdiom == .phone
    #else
      false
    #endif
  }

  /// Whether this is a touch iOS device (iPhone or iPad): the sidebar slides
  /// over the page and the bottom tab bar shows. Catalyst and macOS keep the
  /// sidebar beside the page, with no tab bar.
  static var isTouchDevice: Bool {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      true
    #else
      false
    #endif
  }
}
