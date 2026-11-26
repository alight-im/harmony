import HarmonyPluginWire
import SwiftUI

/// Draws one node of a Wasm app's tree with Apple's SwiftUI, and its children.
///
/// The app resolved its views into the tree; this rebuilds them as native
/// views, so layout, scrolling, text input and animation all run here, and
/// only taps, writes and appearances go back to the app.
struct WasmNodeView: View {
  let node: PluginNode
  let host: WasmAppHost

  var body: some View {
    interactive(styled(content))
  }

  // MARK: Kinds

  @ViewBuilder
  private var content: some View {
    switch node.kind {
    case .vStack(let alignment, let spacing):
      VStack(alignment: alignment.swiftUI, spacing: spacing.map { CGFloat($0) }) { children }
    case .hStack(let alignment, let spacing):
      HStack(alignment: alignment.swiftUI, spacing: spacing.map { CGFloat($0) }) { children }
    case .zStack(let alignment):
      ZStack(alignment: alignment.swiftUI) { children }
    case .lazyVStack(let alignment, let spacing):
      LazyVStack(alignment: alignment.swiftUI, spacing: spacing.map { CGFloat($0) }) { children }
    case .lazyHStack(let alignment, let spacing):
      LazyHStack(alignment: alignment.swiftUI, spacing: spacing.map { CGFloat($0) }) { children }
    case .scroll(let horizontal, let vertical):
      ScrollView(axes(horizontal: horizontal, vertical: vertical)) { children }
    case .padding(let insets):
      ZStack { children }.padding(EdgeInsets(top: insets.top, leading: insets.leading, bottom: insets.bottom, trailing: insets.trailing))
    case .frame(let width, let height, let alignment):
      ZStack { children }.frame(width: width.map { CGFloat($0) }, height: height.map { CGFloat($0) }, alignment: alignment.swiftUI)
    case .flexibleFrame(let frame):
      ZStack { children }
        .frame(
          minWidth: frame.minWidth.map { CGFloat($0) }, idealWidth: frame.idealWidth.map { CGFloat($0) },
          maxWidth: frame.fillsWidth ? .infinity : frame.maxWidth.map { CGFloat($0) },
          minHeight: frame.minHeight.map { CGFloat($0) }, idealHeight: frame.idealHeight.map { CGFloat($0) },
          maxHeight: frame.fillsHeight ? .infinity : frame.maxHeight.map { CGFloat($0) }, alignment: frame.alignment.swiftUI)
    case .layered(let alignment, let primary):
      layered(alignment: alignment.swiftUI, primary: primary)
    case .group:
      children
    case .spacer(let minLength):
      Spacer(minLength: minLength.map { CGFloat($0) })
    case .text(let text):
      Text(Self.attributed(text))
        .lineLimit(text.lineLimit)
        .lineSpacing(text.lineSpacing)
        .multilineTextAlignment(text.alignment.text)
    case .shape(let shape):
      shapeView(shape)
    case .fill:
      if let paint = node.look.paint { Rectangle().fill(paint.style) } else { Color.clear }
    case .control(let control):
      WasmControlView(control: control, node: node, host: host)
    case .glass(let glass):
      ZStack { children }.modifier(WasmGlassEffect(glass: glass))
    case .symbol(let symbol):
      Image(systemName: symbol.name)
        .font(.system(size: symbol.pointSize))
        .foregroundStyle(symbol.color.swiftUI)
    case .keyboardToolbar, .keyboardReplacement:
      // Shown by the App's screen over or in place of the keyboard, not here.
      Color.clear.frame(width: 0, height: 0)
    case .unsupported:
      Color.clear.frame(width: 0, height: 0)
    }
  }

  private var children: some View {
    ForEach(node.children, id: \.key) { WasmNodeView(node: $0, host: host) }
  }

  /// A background or overlay: the primary child sizes it, the children before it sit behind, the ones after on top.
  @ViewBuilder
  private func layered(alignment: Alignment, primary: Int) -> some View {
    if node.children.indices.contains(primary) {
      let behind = node.children[..<primary]
      let above = node.children[(primary + 1)...]
      WasmNodeView(node: node.children[primary], host: host)
        .background(alignment: alignment) {
          ZStack(alignment: alignment) { ForEach(behind, id: \.key) { WasmNodeView(node: $0, host: host) } }
        }
        .overlay(alignment: alignment) {
          ZStack(alignment: alignment) { ForEach(above, id: \.key) { WasmNodeView(node: $0, host: host) } }
        }
    } else {
      ZStack(alignment: alignment) { children }
    }
  }

  @ViewBuilder
  private func shapeView(_ shape: PluginShape) -> some View {
    let paint = node.look.paint?.style ?? AnyShapeStyle(.foreground)
    if let stroke = node.look.stroke {
      shape.swiftUI.stroke(paint, style: StrokeStyle(lineWidth: stroke.lineWidth, dash: stroke.dash.map { CGFloat($0) }))
    } else {
      shape.swiftUI.fill(paint)
    }
  }

  private func axes(horizontal: Bool, vertical: Bool) -> Axis.Set {
    var axes: Axis.Set = []
    if horizontal { axes.insert(.horizontal) }
    if vertical { axes.insert(.vertical) }
    return axes
  }

  // MARK: Look and events

  @ViewBuilder
  private func clipped(_ view: some View) -> some View {
    if let clip = node.look.clip { view.clipShape(clip.swiftUI) } else { view }
  }

  private func styled(_ view: some View) -> some View {
    let look = node.look
    return clipped(view)
      .scaleEffect(x: look.scaleX, y: look.scaleY)
      .rotationEffect(.degrees(look.rotation))
      .offset(x: look.offsetX, y: look.offsetY)
      .opacity(look.opacity)
  }

  @ViewBuilder
  private func interactive(_ view: some View) -> some View {
    let appear = node.handle(.appear)
    let disappear = node.handle(.disappear)
    let task = node.handle(.taskStart)
    let cancel = node.handle(.taskCancel)
    let base = view
      .onAppear {
        if let appear { host.fire(appear) }
        if let task { host.fire(task) }
      }
      .onDisappear {
        if let disappear { host.fire(disappear) }
        if let cancel { host.fire(cancel) }
      }
    if let tap = node.handle(.tap), !node.isControl {
      Button { host.fire(tap) } label: { base.contentShape(Rectangle()) }
        .buttonStyle(.plain)
    } else {
      base
    }
  }

  // MARK: Text

  static func attributed(_ text: PluginText) -> AttributedString {
    var result = AttributedString()
    for run in text.runs {
      var part = AttributedString(run.string)
      part.font = run.font.swiftUI
      part.foregroundColor = run.color.swiftUI
      if run.underline { part.underlineStyle = .single }
      if run.strikethrough { part.strikethroughStyle = .single }
      if let kerning = run.kerning { part.kern = kerning }
      result += part
    }
    return result
  }
}
