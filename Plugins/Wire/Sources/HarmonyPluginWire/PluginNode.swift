/// One node of a Harmony app's view tree, as the host draws it.
///
/// The plugin resolves its SwiftUI views (KwiftUI) and records each resolved
/// node here: what it lays out (`kind`), how it is painted (`look`), the
/// closures that stay in the plugin (`handles`) and its children.
public struct PluginNode: Codable, Hashable, Sendable {
  public var key: PluginKey
  public var kind: PluginKind
  public var look: PluginLook
  public var handles: [PluginHandle]
  public var children: [PluginNode]

  public init(
    key: PluginKey, kind: PluginKind, look: PluginLook = PluginLook(), handles: [PluginHandle] = [],
    children: [PluginNode] = []
  ) {
    self.key = key
    self.kind = kind
    self.look = look
    self.handles = handles
    self.children = children
  }

  /// The handle of `kind`, when the node has one.
  public func handle(_ kind: PluginHandle.Kind) -> PluginHandle? {
    handles.first { $0.kind == kind }
  }
}

/// How a node is told apart from its siblings: by position, or by the
/// identity the plugin gave it with `id(_:)`.
public enum PluginKey: Codable, Hashable, Sendable {
  case index(Int)
  case id(String)
}

/// What a node lays out.
public enum PluginKind: Codable, Hashable, Sendable {
  case vStack(alignment: PluginHorizontalAlignment, spacing: Double?)
  case hStack(alignment: PluginVerticalAlignment, spacing: Double?)
  case zStack(alignment: PluginAlignment)
  case lazyVStack(alignment: PluginHorizontalAlignment, spacing: Double?)
  case lazyHStack(alignment: PluginVerticalAlignment, spacing: Double?)
  /// A scroll view over its children, stacked along its axis.
  case scroll(horizontal: Bool, vertical: Bool)
  case padding(PluginInsets)
  case frame(width: Double?, height: Double?, alignment: PluginAlignment)
  case flexibleFrame(PluginFlexibleFrame)
  /// Its child at `primary` sizes it; the children before it are drawn
  /// behind (backgrounds), the ones after in front (overlays).
  case layered(alignment: PluginAlignment, primary: Int)
  /// Passes its children through: a modifier with no layout of its own.
  case group
  case spacer(minLength: Double?)
  case text(PluginText)
  case shape(PluginShape)
  /// Takes all the room offered and draws `look.paint` over it, like `Color`.
  case fill
  case control(PluginControl)
  /// Its children over a pane of the platform's Liquid Glass (ALIGHT.md,
  /// What the App UI wire gains).
  case glass(PluginGlass)
  /// One of the platform's symbols, by name.
  case symbol(PluginSymbol)
  /// Its children shown over the keyboard while one of the App's editors
  /// is focused, not in the layout.
  case keyboardToolbar
  /// Its children shown in the keyboard's place while present.
  case keyboardReplacement
  /// Something the plugin could not express; drawn as empty room.
  case unsupported(String)
}

/// A pane of Liquid Glass behind a node's children.
public struct PluginGlass: Codable, Hashable, Sendable {
  public enum Shape: String, Codable, Hashable, Sendable { case capsule, circle, roundedRectangle }

  public var shape: Shape
  /// The corner radius of a rounded rectangle.
  public var cornerRadius: Double
  public var tint: PluginColor?
  /// Whether it reacts to touches as Apple's interactive glass does.
  public var isInteractive: Bool

  public init(shape: Shape, cornerRadius: Double = 0, tint: PluginColor? = nil, isInteractive: Bool = false) {
    self.shape = shape
    self.cornerRadius = cornerRadius
    self.tint = tint
    self.isInteractive = isInteractive
  }
}

/// A platform symbol by name, at a point size, in a color.
public struct PluginSymbol: Codable, Hashable, Sendable {
  public var name: String
  public var pointSize: Double
  public var color: PluginColor

  public init(name: String, pointSize: Double, color: PluginColor) {
    self.name = name
    self.pointSize = pointSize
    self.color = color
  }
}

public enum PluginHorizontalAlignment: String, Codable, Hashable, Sendable {
  case leading, center, trailing
}

public enum PluginVerticalAlignment: String, Codable, Hashable, Sendable {
  case top, center, bottom, firstTextBaseline, lastTextBaseline
}

public struct PluginAlignment: Codable, Hashable, Sendable {
  public var horizontal: PluginHorizontalAlignment
  public var vertical: PluginVerticalAlignment

  public init(horizontal: PluginHorizontalAlignment, vertical: PluginVerticalAlignment) {
    self.horizontal = horizontal
    self.vertical = vertical
  }

  public static let center = PluginAlignment(horizontal: .center, vertical: .center)
}

public struct PluginInsets: Codable, Hashable, Sendable {
  public var top: Double
  public var leading: Double
  public var bottom: Double
  public var trailing: Double

  public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
    self.top = top
    self.leading = leading
    self.bottom = bottom
    self.trailing = trailing
  }
}

/// `frame(minWidth:idealWidth:maxWidth:minHeight:idealHeight:maxHeight:alignment:)`;
/// `nil` leaves a bound alone, and `.infinity` travels as `nil` in `maxWidth`
/// and `maxHeight` with `fillsWidth` or `fillsHeight` set.
public struct PluginFlexibleFrame: Codable, Hashable, Sendable {
  public var minWidth: Double?
  public var idealWidth: Double?
  public var maxWidth: Double?
  public var fillsWidth: Bool
  public var minHeight: Double?
  public var idealHeight: Double?
  public var maxHeight: Double?
  public var fillsHeight: Bool
  public var alignment: PluginAlignment

  public init(
    minWidth: Double? = nil, idealWidth: Double? = nil, maxWidth: Double? = nil, fillsWidth: Bool = false,
    minHeight: Double? = nil, idealHeight: Double? = nil, maxHeight: Double? = nil, fillsHeight: Bool = false,
    alignment: PluginAlignment = .center
  ) {
    self.minWidth = minWidth
    self.idealWidth = idealWidth
    self.maxWidth = maxWidth
    self.fillsWidth = fillsWidth
    self.minHeight = minHeight
    self.idealHeight = idealHeight
    self.maxHeight = maxHeight
    self.fillsHeight = fillsHeight
    self.alignment = alignment
  }
}

/// A closure that stays in the plugin; the host sends its `id` back when it fires.
public struct PluginHandle: Codable, Hashable, Sendable {
  public enum Kind: String, Codable, Hashable, Sendable {
    case tap, appear, disappear, taskStart, taskCancel
    /// A value the person entered into a control; it comes back with a `PluginValue`.
    case write
    /// The size the host laid the node out with, for `onGeometryChange`.
    case geometry
  }

  public var kind: Kind
  public var id: Int

  public init(kind: Kind, id: Int) {
    self.kind = kind
    self.id = id
  }
}
