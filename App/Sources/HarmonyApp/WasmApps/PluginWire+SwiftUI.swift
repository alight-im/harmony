import HarmonyPluginWire
import SwiftUI

// The wire format's values as SwiftUI values, for the Wasm app views.

extension PluginNode {
  var isControl: Bool {
    if case .control = kind { return true }
    return false
  }
}

extension PluginHorizontalAlignment {
  var swiftUI: HorizontalAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }

  var text: TextAlignment {
    switch self {
    case .leading: .leading
    case .center: .center
    case .trailing: .trailing
    }
  }
}

extension PluginVerticalAlignment {
  var swiftUI: VerticalAlignment {
    switch self {
    case .top: .top
    case .center: .center
    case .bottom: .bottom
    case .firstTextBaseline: .firstTextBaseline
    case .lastTextBaseline: .lastTextBaseline
    }
  }
}

extension PluginAlignment {
  var swiftUI: Alignment { Alignment(horizontal: horizontal.swiftUI, vertical: vertical.swiftUI) }
}

extension HarmonyPluginWire.PluginColor {
  var swiftUI: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

extension PluginPaint {
  var style: AnyShapeStyle {
    func gradient(_ stops: [PluginGradientStop]) -> Gradient {
      Gradient(stops: stops.map { Gradient.Stop(color: $0.color.swiftUI, location: $0.location) })
    }
    return switch self {
    case .color(let color): AnyShapeStyle(color.swiftUI)
    case .linearGradient(let stops, let start, let end):
      AnyShapeStyle(LinearGradient(gradient: gradient(stops), startPoint: start.unit, endPoint: end.unit))
    case .radialGradient(let stops, let center, let startRadius, let endRadius):
      AnyShapeStyle(RadialGradient(gradient: gradient(stops), center: center.unit, startRadius: startRadius, endRadius: endRadius))
    case .angularGradient(let stops, let center, let startAngle, let endAngle):
      AnyShapeStyle(AngularGradient(gradient: gradient(stops), center: center.unit, startAngle: .radians(startAngle), endAngle: .radians(endAngle)))
    case .material(let thickness):
      switch thickness {
      case 0: AnyShapeStyle(.ultraThinMaterial)
      case 1: AnyShapeStyle(.thinMaterial)
      case 3: AnyShapeStyle(.thickMaterial)
      case 4: AnyShapeStyle(.ultraThickMaterial)
      default: AnyShapeStyle(.regularMaterial)
      }
    }
  }
}

extension PluginPoint {
  var unit: UnitPoint { UnitPoint(x: x, y: y) }
}

extension PluginShape {
  var swiftUI: AnyShape {
    switch self {
    case .rectangle: AnyShape(Rectangle())
    case .roundedRectangle(let width, let height, let continuous):
      AnyShape(RoundedRectangle(cornerSize: CGSize(width: width, height: height), style: continuous ? .continuous : .circular))
    case .ellipse: AnyShape(Ellipse())
    case .circle: AnyShape(Circle())
    case .capsule(let continuous): AnyShape(Capsule(style: continuous ? .continuous : .circular))
    }
  }
}

extension PluginFont {
  var swiftUI: Font {
    let design: Font.Design =
      switch self.design {
      case "serif": .serif
      case "rounded": .rounded
      case "monospaced": .monospaced
      default: .default
      }
    var font: Font =
      if let textStyle, let style = Self.styles[textStyle] { .system(style, design: design) } else { .system(size: size, design: design) }
    if let weight { font = font.weight(Self.weight(weight)) }
    if isItalic { font = font.italic() }
    if isMonospacedDigit { font = font.monospacedDigit() }
    return font
  }

  private static let styles: [String: Font.TextStyle] = [
    "largeTitle": .largeTitle, "title": .title, "title2": .title2, "title3": .title3, "headline": .headline,
    "subheadline": .subheadline, "body": .body, "callout": .callout, "footnote": .footnote, "caption": .caption, "caption2": .caption2,
  ]

  /// The nearest of SwiftUI's weights; Kios uses the same scale.
  private static func weight(_ value: Double) -> Font.Weight {
    let weights: [(Double, Font.Weight)] = [
      (-0.8, .ultraLight), (-0.6, .thin), (-0.4, .light), (0, .regular), (0.23, .medium), (0.3, .semibold), (0.4, .bold), (0.56, .heavy),
      (0.62, .black),
    ]
    return weights.min { abs($0.0 - value) < abs($1.0 - value) }!.1
  }
}
