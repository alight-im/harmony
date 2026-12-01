import HarmonyUI
import SwiftUI

/// Sizes, type and colours of the Apps pages, measured from the reference.
enum AppsStyle {
  /// Left and right of the page's content.
  static let margin: CGFloat = 16
  /// A list row's icon, and the installed strip's tiles.
  static let rowIcon: CGFloat = 44
  /// A skill row's icon.
  static let skillIcon: CGFloat = 42
  /// The icon at the top of a plugin's page.
  static let heroIcon: CGFloat = 52
  /// The icon in the settings header card.
  static let headerIcon: CGFloat = 44
  /// Between the tiles of the installed strip.
  static let stripSpacing: CGFloat = 12
  /// How many installed tiles show before the "+N" tile.
  static let stripLimit = 5
  /// From one list row's top to the next.
  static let rowPitch: CGFloat = 75
  /// Rounded corners of cards on the settings page.
  static let cardRadius: CGFloat = 24
  /// A row inside a settings card.
  static let cardRowHeight: CGFloat = 48
  /// The tall capsule button at the bottom of a plugin's page.
  static let actionHeight: CGFloat = 48

  /// A shelf's title: "Installed ›", "Popular ›".
  static let shelfTitle = Font.system(size: 17, weight: .semibold)
  static let rowTitle = Font.system(size: 19)
  static let rowDetail = Font.system(size: 15)
  /// A plugin's name at the top of its page.
  static let heroTitle = Font.system(size: 30)
  /// A section's title on a plugin's page: "App", "Skills", "Information".
  static let sectionTitle = Font.system(size: 17, weight: .semibold)
  static let body = Font.system(size: 17)
  /// One line of ``body`` text with the description's line spacing.
  static let bodyLineHeight: CGFloat = 25.5

  /// The page, cards, the "+N" tile and hairlines: the system's colors.
  static var page: Color { .harmonySystemBackground }
  static var card: Color { .harmonySurface }
  #if os(iOS)
    static var tile: Color { Color(uiColor: .tertiarySystemBackground) }
    static var hairline: Color { Color(uiColor: .separator) }
    /// Linked values and "More".
    static var link: Color { Color(uiColor: .link) }
  #else
    static var tile: Color { Color(nsColor: .quaternaryLabelColor) }
    static var hairline: Color { Color(nsColor: .separatorColor) }
    static var link: Color { Color(nsColor: .linkColor) }
  #endif
}
