import HarmonyPluginWire
import SwiftUI

/// Draws a node over a pane of the platform's Liquid Glass (ALIGHT.md, What
/// the App UI wire gains).
struct WasmGlassEffect: ViewModifier {
  let glass: PluginGlass

  func body(content: Content) -> some View {
    let style = Self.style(glass)
    switch glass.shape {
    case .capsule: content.glassEffect(style, in: Capsule())
    case .circle: content.glassEffect(style, in: Circle())
    case .roundedRectangle:
      content.glassEffect(style, in: RoundedRectangle(cornerRadius: glass.cornerRadius, style: .continuous))
    }
  }

  private static func style(_ glass: PluginGlass) -> Glass {
    var style = Glass.regular
    if let tint = glass.tint { style = style.tint(tint.swiftUI) }
    if glass.isInteractive { style = style.interactive() }
    return style
  }
}
