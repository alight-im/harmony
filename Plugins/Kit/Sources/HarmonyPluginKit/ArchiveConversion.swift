@_spi(KiosRemote) import KSwiftUICore
import HarmonyPluginWire

/// Turns Kios's resolved archive into the tree the Harmony host draws.
///
/// The archive is Kios's own record of a resolved view (layout, paint and
/// handles per node). The host never sees it: this is the one place that
/// knows both sides, so a new Kios case is a compile error here, not a
/// silent gap on the host.
struct ArchiveConversion {
  /// The handles met while converting, by id, so the runtime can fire them.
  private(set) var handles: [Int: _HandleRef] = [:]

  mutating func node(_ record: _NodeRecord) -> PluginNode {
    let twin = record.twin
    var node = PluginNode(
      key: Self.key(record.key), kind: .group, look: look(twin),
      handles: twin.handles.map { ref in
        handles[ref.id] = ref
        return PluginHandle(kind: Self.handleKind(ref.kind), id: ref.id)
      })
    node.kind = kind(twin)
    if case .registered(let spec) = twin.layout, spec.kind == HarmonyHostKind.richText,
      let field = Self.firstTextField(in: record)
    {
      // The editor wraps a text field: it takes the field's text and write
      // handle, and the host draws its native rich-text editor.
      let inner = self.node(field)
      node.handles += inner.handles
      if case .control(.textField(let text, _, _)) = inner.kind {
        node.kind = .control(.richText(
          text: text, prompt: spec.strings["prompt"] ?? "", editor: spec.strings["editor"] ?? "",
          size: spec.numbers["size"] ?? 17, weight: spec.numbers["weight"] ?? 0))
      }
      return node
    }
    if let field = textField(record, handles: node.handles) {
      // A text field resolves to its text with a write handle; the host draws a real field.
      node.kind = .control(field)
      return node
    }
    node.children = record.children.map { self.node($0) }
    return node
  }

  // MARK: Kinds

  private func kind(_ twin: _NodeTwin) -> PluginKind {
    switch twin.layout {
    case .vStack(let alignment, let spacing): .vStack(alignment: Self.horizontal(alignment), spacing: spacing)
    case .hStack(let alignment, let spacing): .hStack(alignment: Self.vertical(alignment), spacing: spacing)
    case .zStack(let alignment): .zStack(alignment: Self.alignment(alignment))
    case .padding(let top, let leading, let bottom, let trailing):
      .padding(PluginInsets(top: top, leading: leading, bottom: bottom, trailing: trailing))
    case .frame(let width, let height, let alignment): .frame(width: width, height: height, alignment: Self.alignment(alignment))
    case .flexFrame(let minWidth, let idealWidth, let maxWidth, let minHeight, let idealHeight, let maxHeight, let alignment):
      .flexibleFrame(
        PluginFlexibleFrame(
          minWidth: Self.finite(minWidth), idealWidth: Self.finite(idealWidth), maxWidth: Self.finite(maxWidth),
          fillsWidth: maxWidth?.value == .infinity, minHeight: Self.finite(minHeight), idealHeight: Self.finite(idealHeight),
          maxHeight: Self.finite(maxHeight), fillsHeight: maxHeight?.value == .infinity, alignment: Self.alignment(alignment)))
    case .identity, .fixedSize: .group
    case .image:
      if case .symbol(let name, let pointSize, _, let color)? = twin.draw {
        .symbol(PluginSymbol(name: name, pointSize: pointSize, color: Self.color(color)))
      } else {
        .unsupported("Image")
      }
    case .layered(let alignment, let primaryIndex): .layered(alignment: Self.alignment(alignment), primary: primaryIndex)
    case .flexibleLeaf: .fill
    case .geometryReader: .unsupported("GeometryReader")
    case .lazyVStack(let alignment, let spacing): .lazyVStack(alignment: Self.horizontal(alignment), spacing: spacing)
    case .lazyHStack(let alignment, let spacing): .lazyHStack(alignment: Self.vertical(alignment), spacing: spacing)
    case .grid(_, _, let verticalSpacing): .vStack(alignment: .center, spacing: verticalSpacing)
    case .registered(let spec): registered(spec)
    case .spacer(_, let minLength): .spacer(minLength: minLength)
    case .text(let text): .text(self.text(text, color: Self.textColor(twin.draw)))
    case .shape(let shape): .shape(Self.shape(shape))
    case .hostPrimitive(let spec): .control(control(spec))
    case .unsupported(let name): .unsupported(name)
    }
  }

  private func registered(_ spec: _HostPrimitiveSpec) -> PluginKind {
    switch spec.kind {
    case "scrollView":
      // `Axis.Set`: horizontal is 1, vertical 2.
      let axes = Int(spec.numbers["axes"] ?? 2)
      return .scroll(horizontal: axes & 1 != 0, vertical: axes & 2 != 0)
    case "lazyGrid":
      let vertical = (spec.numbers["vertical"] ?? 1) != 0
      let spacing = spec.numbers["spacing"]
      return vertical ? .lazyVStack(alignment: .center, spacing: spacing) : .lazyHStack(alignment: .center, spacing: spacing)
    case HarmonyHostKind.glass:
      let shape = PluginGlass.Shape(rawValue: spec.strings["shape"] ?? "") ?? .capsule
      return .glass(PluginGlass(
        shape: shape, cornerRadius: spec.numbers["cornerRadius"] ?? 0,
        isInteractive: (spec.numbers["interactive"] ?? 0) != 0))
    case HarmonyHostKind.keyboardToolbar: return .keyboardToolbar
    case HarmonyHostKind.keyboardReplacement: return .keyboardReplacement
    default:
      return .unsupported(spec.kind)
    }
  }

  /// The first record under `record` that has a write handle: the text
  /// field a rich-text editor wraps.
  private static func firstTextField(in record: _NodeRecord) -> _NodeRecord? {
    for child in record.children {
      if child.twin.handles.contains(where: { $0.kind == .write }) { return child }
      if let found = firstTextField(in: child) { return found }
    }
    return nil
  }

  private func control(_ spec: _HostPrimitiveSpec) -> PluginControl {
    switch spec.kind {
    case "switch": .toggle(isOn: (spec.numbers["isOn"] ?? 0) != 0, tint: spec.colors["tint"].map(Self.color))
    case "slider": .slider(fraction: spec.numbers["fraction"] ?? 0)
    case "stepper": .stepper
    case "progressBar": .progress(fraction: spec.numbers["fraction"])
    default: .progress(fraction: nil)
    }
  }

  /// A node with a write handle whose content is only text, with no control
  /// of its own, is a text field. Kios draws an empty field's prompt in the
  /// secondary style, at half opacity, so a translucent text is the prompt.
  /// A text-field primitive in Kios's archive will replace this guess.
  private func textField(_ record: _NodeRecord, handles: [PluginHandle]) -> PluginControl? {
    guard handles.contains(where: { $0.kind == .write }), !Self.containsControl(record) else { return nil }
    let texts = Self.texts(record)
    guard !texts.isEmpty else { return nil }
    let shown = texts.map(\.string).joined()
    let isPrompt = texts.allSatisfy { $0.alpha < 1 }
    return .textField(text: isPrompt ? "" : shown, prompt: isPrompt ? shown : "", isSecure: false)
  }

  private static func containsControl(_ record: _NodeRecord) -> Bool {
    if case .hostPrimitive = record.twin.layout { return true }
    return record.children.contains(where: containsControl)
  }

  /// The texts under `record`, with the opacity they draw at.
  private static func texts(_ record: _NodeRecord) -> [(string: String, alpha: Double)] {
    if case .text(let text) = record.twin.layout {
      let string = text.runs.isEmpty ? text.content : text.runs.map(\.string).joined()
      let color = text.runs.first?.color ?? (record.twin.draw.flatMap { if case .text(let color) = $0 { color } else { nil } })
      return [(string, (color?.alpha ?? 1) * record.twin.opacity)]
    }
    return record.children.flatMap(texts)
  }

  // MARK: Text

  private func text(_ twin: _TextTwin, color: PluginColor) -> PluginText {
    let runs: [PluginTextRun] =
      twin.runs.isEmpty
      ? [PluginTextRun(string: twin.content, font: Self.font(twin.font), color: color)]
      : twin.runs.map { run in
        PluginTextRun(
          string: run.string, font: Self.font(run.font), color: Self.color(run.color), underline: run.underline,
          strikethrough: run.strikethrough, kerning: run.kerning)
      }
    let alignment: PluginHorizontalAlignment =
      switch twin.alignment {
      case "center": .center
      case "trailing": .trailing
      default: .leading
      }
    return PluginText(runs: runs, alignment: alignment, lineLimit: twin.lineLimit, lineSpacing: twin.lineSpacing)
  }

  private static func font(_ twin: _FontTwin) -> PluginFont {
    PluginFont(
      textStyle: twin.kind == .textStyle ? twin.textStyle : nil, size: twin.size, weight: twin.weight, design: twin.design,
      isItalic: twin.isItalic, isMonospacedDigit: twin.isMonospacedDigit)
  }

  private static func textColor(_ draw: _DrawTwin?) -> PluginColor {
    if case .text(let color) = draw { return Self.color(color) }
    return PluginColor(red: 0, green: 0, blue: 0)
  }

  // MARK: Look

  private func look(_ twin: _NodeTwin) -> PluginLook {
    var look = PluginLook(opacity: twin.opacity, offsetX: twin.renderOffsetWidth, offsetY: twin.renderOffsetHeight)
    switch twin.draw {
    case .fillColor(let color): look.paint = .color(Self.color(color))
    case .shape(let paint, let mode, _, _):
      look.paint = Self.paint(paint)
      if case .stroke(let lineWidth, _, _, _, let dash, _) = mode { look.stroke = PluginStroke(lineWidth: lineWidth, dash: dash) }
    case .text, .hostPrimitive, .symbol, nil: break
    }
    if let clip = twin.clip { look.clip = Self.shape(clip.shape) }
    if let geometry = twin.geometry {
      switch geometry.kind {
      case .offset(let width, let height):
        look.offsetX += width
        look.offsetY += height
      case .scale(let width, let height, _, _):
        look.scaleX = width
        look.scaleY = height
      case .rotation(let radians, _, _): look.rotation = radians * 180 / .pi
      case .transform, .projection, .rotation3D: break
      }
    }
    return look
  }

  private static func paint(_ twin: _PaintTwin) -> PluginPaint? {
    func stops(_ stops: [_GradientStopData]) -> [PluginGradientStop] {
      stops.map { PluginGradientStop(color: color($0.color), location: $0.location) }
    }
    return switch twin {
    case .color(let color): .color(Self.color(color))
    case .linearGradient(let s, let startX, let startY, let endX, let endY):
      .linearGradient(stops: stops(s), start: PluginPoint(x: startX, y: startY), end: PluginPoint(x: endX, y: endY))
    case .radialGradient(let s, let centerX, let centerY, let startRadius, let endRadius):
      .radialGradient(stops: stops(s), center: PluginPoint(x: centerX, y: centerY), startRadius: startRadius, endRadius: endRadius)
    case .angularGradient(let s, let centerX, let centerY, let startAngle, let endAngle):
      .angularGradient(stops: stops(s), center: PluginPoint(x: centerX, y: centerY), startAngle: startAngle, endAngle: endAngle)
    case .material(let kind, _): .material(thickness: kind)
    case .unsupported: nil
    }
  }

  private static func shape(_ twin: _ShapeTwin) -> PluginShape {
    switch twin {
    case .fixedDirection(let inner): shape(inner)
    case .rectangle: .rectangle
    case .roundedRectangle(let width, let height, let continuous, _):
      .roundedRectangle(cornerWidth: width, cornerHeight: height, continuous: continuous)
    case .ellipse: .ellipse
    case .circle: .circle
    case .capsule(let continuous, _): .capsule(continuous: continuous)
    }
  }

  private static func color(_ data: _RGBAData) -> PluginColor {
    PluginColor(red: data.red, green: data.green, blue: data.blue, alpha: data.alpha)
  }

  // MARK: Small values

  private static func key(_ element: _PathElement) -> PluginKey {
    switch element {
    case .index(let index): .index(index)
    case .id(let id): .id(id)
    }
  }

  private static func handleKind(_ kind: _HandleKind) -> PluginHandle.Kind {
    switch kind {
    case .appear: .appear
    case .disappear: .disappear
    case .taskStart: .taskStart
    case .taskCancel: .taskCancel
    case .tap: .tap
    case .write: .write
    case .geometry: .geometry
    }
  }

  private static func finite(_ extent: _Extent?) -> Double? {
    guard let value = extent?.value, value.isFinite else { return nil }
    return value
  }

  private static func horizontal(_ name: _AlignmentName) -> PluginHorizontalAlignment {
    switch name {
    case .leading, .listRowSeparatorLeading: .leading
    case .trailing, .listRowSeparatorTrailing: .trailing
    default: .center
    }
  }

  private static func vertical(_ name: _AlignmentName) -> PluginVerticalAlignment {
    switch name {
    case .top: .top
    case .bottom: .bottom
    case .firstTextBaseline: .firstTextBaseline
    case .lastTextBaseline: .lastTextBaseline
    default: .center
    }
  }

  private static func alignment(_ twin: _AlignmentTwin) -> PluginAlignment {
    PluginAlignment(horizontal: horizontal(twin.horizontal), vertical: vertical(twin.vertical))
  }
}
