import Foundation

/// Which set of greys the app paints with, picked in Developer › UI.
enum ColorPalette: String, CaseIterable, Identifiable, Sendable {
  /// The system's own colors, with pure black (AMOLED) pages in dark.
  case harmony
  /// Neutral greys without the system's blue cast, and a near-white sidebar.
  case foreign

  var id: Self { self }

  var title: String {
    switch self {
    case .harmony: "Harmony"
    case .foreign: "Foreign"
    }
  }

  /// Where the palette is kept; the color tokens read it when they resolve.
  static let key = "settings.palette"

  /// The palette stored on this device.
  static var current: ColorPalette {
    UserDefaults.standard.string(forKey: key).flatMap(ColorPalette.init) ?? .harmony
  }
}
