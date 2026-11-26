import SwiftUI

/// Whether the app follows the system's light or dark appearance.
enum ThemeMode: String, CaseIterable, Identifiable {
  case system
  case light
  case dark

  var id: String { rawValue }

  /// The color scheme to force, or `nil` to follow the system.
  var preferredColorScheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}
