/// How a node is painted and placed beyond its layout.
public struct PluginLook: Codable, Hashable, Sendable {
  /// What a `fill` or `shape` node draws with.
  public var paint: PluginPaint?
  /// Set when a `shape` node strokes instead of filling.
  public var stroke: PluginStroke?
  public var opacity: Double
  /// The shape the node's content is clipped to.
  public var clip: PluginShape?
  /// `offset(x:y:)`: moves the drawing, not the layout.
  public var offsetX: Double
  public var offsetY: Double
  public var scaleX: Double
  public var scaleY: Double
  /// Degrees, around the node's center.
  public var rotation: Double

  public init(
    paint: PluginPaint? = nil, stroke: PluginStroke? = nil, opacity: Double = 1, clip: PluginShape? = nil,
    offsetX: Double = 0, offsetY: Double = 0, scaleX: Double = 1, scaleY: Double = 1, rotation: Double = 0
  ) {
    self.paint = paint
    self.stroke = stroke
    self.opacity = opacity
    self.clip = clip
    self.offsetX = offsetX
    self.offsetY = offsetY
    self.scaleX = scaleX
    self.scaleY = scaleY
    self.rotation = rotation
  }
}

/// A color in extended sRGB, components 0...1 (beyond for wide colors).
public struct PluginColor: Codable, Hashable, Sendable {
  public var red: Double
  public var green: Double
  public var blue: Double
  public var alpha: Double

  public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }
}

public struct PluginGradientStop: Codable, Hashable, Sendable {
  public var color: PluginColor
  public var location: Double

  public init(color: PluginColor, location: Double) {
    self.color = color
    self.location = location
  }
}

/// A unit point: 0...1 across the node's bounds.
public struct PluginPoint: Codable, Hashable, Sendable {
  public var x: Double
  public var y: Double

  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }
}

public enum PluginPaint: Codable, Hashable, Sendable {
  case color(PluginColor)
  case linearGradient(stops: [PluginGradientStop], start: PluginPoint, end: PluginPoint)
  case radialGradient(stops: [PluginGradientStop], center: PluginPoint, startRadius: Double, endRadius: Double)
  case angularGradient(stops: [PluginGradientStop], center: PluginPoint, startAngle: Double, endAngle: Double)
  /// A system material, thinnest (0) to thickest (4).
  case material(thickness: Int)
}

public struct PluginStroke: Codable, Hashable, Sendable {
  public var lineWidth: Double
  public var dash: [Double]

  public init(lineWidth: Double, dash: [Double] = []) {
    self.lineWidth = lineWidth
    self.dash = dash
  }
}

public enum PluginShape: Codable, Hashable, Sendable {
  case rectangle
  case roundedRectangle(cornerWidth: Double, cornerHeight: Double, continuous: Bool)
  case ellipse
  case circle
  case capsule(continuous: Bool)
}

/// Styled text: one run per stretch with the same font and color.
public struct PluginText: Codable, Hashable, Sendable {
  public var runs: [PluginTextRun]
  public var alignment: PluginHorizontalAlignment
  public var lineLimit: Int?
  public var lineSpacing: Double

  public init(runs: [PluginTextRun], alignment: PluginHorizontalAlignment = .leading, lineLimit: Int? = nil, lineSpacing: Double = 0) {
    self.runs = runs
    self.alignment = alignment
    self.lineLimit = lineLimit
    self.lineSpacing = lineSpacing
  }

  /// The text without its styling.
  public var string: String { runs.map(\.string).joined() }
}

public struct PluginTextRun: Codable, Hashable, Sendable {
  public var string: String
  public var font: PluginFont
  public var color: PluginColor
  public var underline: Bool
  public var strikethrough: Bool
  public var kerning: Double?

  public init(
    string: String, font: PluginFont, color: PluginColor, underline: Bool = false, strikethrough: Bool = false,
    kerning: Double? = nil
  ) {
    self.string = string
    self.font = font
    self.color = color
    self.underline = underline
    self.strikethrough = strikethrough
    self.kerning = kerning
  }
}

/// A font: a text style (`body`, `title2`…) scales with Dynamic Type; with
/// none, `size` is fixed.
public struct PluginFont: Codable, Hashable, Sendable {
  public var textStyle: String?
  public var size: Double
  /// The weight from -1 (ultra light) to 1 (black), 0 regular; `nil` for the style's own.
  public var weight: Double?
  /// `default`, `serif`, `rounded` or `monospaced`.
  public var design: String
  public var isItalic: Bool
  public var isMonospacedDigit: Bool

  public init(
    textStyle: String? = "body", size: Double = 17, weight: Double? = nil, design: String = "default",
    isItalic: Bool = false, isMonospacedDigit: Bool = false
  ) {
    self.textStyle = textStyle
    self.size = size
    self.weight = weight
    self.design = design
    self.isItalic = isItalic
    self.isMonospacedDigit = isMonospacedDigit
  }
}

/// A control the host draws natively and that reports values with its `write` handle.
public enum PluginControl: Codable, Hashable, Sendable {
  case toggle(isOn: Bool, tint: PluginColor?)
  /// `fraction` is the value's place between the bounds, 0...1.
  case slider(fraction: Double)
  case stepper
  case progress(fraction: Double?)
  case textField(text: String, prompt: String, isSecure: Bool)
  /// A native rich-text editor over `text`, inline-styled Markdown
  /// (ALIGHT.md, Blocks); `editor` names it for ``PluginOutbound/applyTextStyle(editor:style:)``.
  /// `size` and `weight` (-1...1) are the base font, as for a heading.
  case richText(text: String, prompt: String, editor: String, size: Double, weight: Double)
}

/// An inline style an App applies to the selection of one of its editors.
public enum PluginTextStyle: String, Codable, Hashable, Sendable {
  case bold, italic, underline, strikethrough, code, link, math
}
