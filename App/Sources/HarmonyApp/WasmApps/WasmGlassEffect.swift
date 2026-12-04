import HarmonyPluginWire
import AlightUIOutsiderUI
import SwiftUI

/// Draws a node over a pane of the platform's Liquid Glass (PLUGINS.md, Host
/// pieces).
struct WasmGlassEffect: ViewModifier {
  let glass: PluginGlass

  func body(content: Content) -> some View {
    let surface = AlightSurface.glass(interactive: glass.isInteractive, tint: glass.tint?.swiftUI)
    switch glass.shape {
    case .capsule: content.alightSurface(surface, in: Capsule())
    case .circle: content.alightSurface(surface, in: Circle())
    case .roundedRectangle:
      content.alightSurface(surface, in: RoundedRectangle(cornerRadius: glass.cornerRadius, style: .continuous))
    }
  }
}
