import SwiftUI

/// How a plugin or skill's icon is drawn.
enum PluginIcon: Hashable, Sendable {
  /// An image at a URL, drawn edge to edge in the tile.
  case image(URL)
  /// A PNG's bytes, such as an App's icon from the server, drawn edge to edge.
  case picture(Data)
  /// A symbol on a coloured tile, for plugins without artwork.
  case symbol(String, foreground: PluginColor, background: PluginColor)

  /// The neutral icon of a skill without artwork: `</>` on a dark tile.
  static let code = PluginIcon.symbol(
    "chevron.left.forwardslash.chevron.right", foreground: .white, background: .tile)

  /// The icon of an App whose package carries no artwork: a box on an indigo tile.
  static let app = PluginIcon.symbol("shippingbox.fill", foreground: .white, background: .indigo)
}

/// A colour an icon is drawn with, kept as components so icons stay `Sendable` data.
struct PluginColor: Hashable, Sendable {
  var red: Double
  var green: Double
  var blue: Double

  static let white = PluginColor(red: 1, green: 1, blue: 1)
  /// The dark tile behind icons without artwork.
  static let tile = PluginColor(red: 0.17, green: 0.17, blue: 0.18)
  /// The indigo tile behind Apps without artwork.
  static let indigo = PluginColor(red: 0.37, green: 0.36, blue: 0.90)

  var color: Color { Color(red: red, green: green, blue: blue) }
}
