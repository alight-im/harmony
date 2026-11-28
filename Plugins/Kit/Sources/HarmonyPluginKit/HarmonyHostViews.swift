@_spi(KiosRemote) import KSwiftUICore
import KwiftUI
import HarmonyPluginWire

/// Views an App draws with the host's native pieces (PLUGINS.md, Host
/// pieces): Liquid Glass. Each is a container layout that names itself to
/// the host; its children lay out as a stack of overlays.
struct HarmonyHostLayout: Layout, _RegisteredLayout {
  let spec: _HostPrimitiveSpec

  var _hostSpec: _HostPrimitiveSpec { spec }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    subviews.reduce(CGSize.zero) { size, subview in
      let fitted = subview.sizeThatFits(proposal)
      return CGSize(width: max(size.width, fitted.width), height: max(size.height, fitted.height))
    }
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
  }
}

/// The shape of a pane of glass.
public enum HarmonyGlassShape: Sendable {
  case capsule
  case circle
  case roundedRectangle(cornerRadius: Double)
}

extension View {
  /// Draws this view over a pane of the platform's Liquid Glass.
  ///
  /// - Parameters:
  ///   - shape: The pane's shape.
  ///   - isInteractive: Whether the glass reacts to touches, as for buttons.
  public func harmonyGlass(_ shape: HarmonyGlassShape = .capsule, isInteractive: Bool = false) -> some View {
    var numbers: [String: Double] = ["interactive": isInteractive ? 1 : 0]
    let name: String
    switch shape {
    case .capsule: name = "capsule"
    case .circle: name = "circle"
    case .roundedRectangle(let radius):
      name = "roundedRectangle"
      numbers["cornerRadius"] = radius
    }
    return HarmonyHostLayout(
      spec: _HostPrimitiveSpec(kind: HarmonyHostKind.glass, numbers: numbers, strings: ["shape": name])
    ) { self }
  }
}

/// The kinds the host knows these views by.
enum HarmonyHostKind {
  static let glass = "harmony.glass"
}
