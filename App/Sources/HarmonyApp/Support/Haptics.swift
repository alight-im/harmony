import Foundation

#if os(iOS)
  import UIKit
#endif

/// The app's haptic taps, all behind the Haptics setting (``DeviceSettings/haptics``).
/// No-ops off iOS.
@MainActor
enum Haptics {
  /// The intensity of a tap.
  enum Weight {
    case light
    case soft
    case medium
  }

  /// Whether the person leaves haptics on; read where they play, so a change
  /// in Settings applies at once.
  static var isEnabled: Bool {
    UserDefaults.standard.object(forKey: DeviceSettings.hapticsKey) as? Bool ?? true
  }

  static func tap(_ weight: Weight) {
    #if os(iOS)
      guard isEnabled else { return }
      let style: UIImpactFeedbackGenerator.FeedbackStyle =
        switch weight {
        case .light: .light
        case .soft: .soft
        case .medium: .medium
        }
      UIImpactFeedbackGenerator(style: style).impactOccurred()
    #endif
  }

  static func selection() {
    #if os(iOS)
      guard isEnabled else { return }
      UISelectionFeedbackGenerator().selectionChanged()
    #endif
  }
}
