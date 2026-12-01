@_spi(KiosRemote) import KSwiftUICore
import KwiftUI
import HarmonyPluginWire

/// Views an App draws with the host's native pieces (ALIGHT.md, What the App
/// UI wire gains): Liquid Glass, a rich-text editor, a keyboard toolbar and a
/// keyboard replacement. Each is a container layout that names itself to the
/// host; its children lay out as a stack of overlays.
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

/// Shown over the keyboard while one of the App's editors is focused.
public struct HarmonyKeyboardToolbar<Content: View>: View {
  let content: Content

  public init(@ViewBuilder content: () -> Content) { self.content = content() }

  public var body: some View {
    HarmonyHostLayout(spec: _HostPrimitiveSpec(kind: HarmonyHostKind.keyboardToolbar)) { content }
  }
}

/// Shown in the keyboard's place while it is in the tree.
public struct HarmonyKeyboardReplacement<Content: View>: View {
  let content: Content

  public init(@ViewBuilder content: () -> Content) { self.content = content() }

  public var body: some View {
    HarmonyHostLayout(spec: _HostPrimitiveSpec(kind: HarmonyHostKind.keyboardReplacement)) { content }
  }
}

/// A native rich-text editor over inline-styled Markdown (ALIGHT.md, Blocks).
/// The host edits it and writes each change back to `text`.
public struct HarmonyRichTextEditor: View {
  let editor: String
  let prompt: String
  let size: Double
  let weight: Double
  @Binding var text: String

  /// - Parameters:
  ///   - editor: The editor's name, for ``HarmonyHost/applyTextStyle(_:to:)``.
  ///   - prompt: Shown while empty.
  ///   - size: The base font size, larger for headings.
  ///   - weight: The base font weight, -1 (ultra light) to 1 (black).
  ///   - text: The Markdown being edited.
  public init(_ editor: String, prompt: String, size: Double = 17, weight: Double = 0, text: Binding<String>) {
    self.editor = editor
    self.prompt = prompt
    self.size = size
    self.weight = weight
    _text = text
  }

  public var body: some View {
    HarmonyHostLayout(
      spec: _HostPrimitiveSpec(
        kind: HarmonyHostKind.richText, numbers: ["size": size, "weight": weight],
        strings: ["editor": editor, "prompt": prompt])
    ) {
      TextField(prompt, text: $text)
    }
  }
}

/// The kinds the host knows these views by.
enum HarmonyHostKind {
  static let glass = "harmony.glass"
  static let richText = "harmony.richText"
  static let keyboardToolbar = "harmony.keyboardToolbar"
  static let keyboardReplacement = "harmony.keyboardReplacement"
}

/// What an App asks of the host beyond drawing.
@MainActor
public enum HarmonyHost {
  /// Ask AI: the host closes the App and starts a new chat mentioning it,
  /// attaching the Alight page `attachPage` when given (ALIGHT.md, Ask AI).
  public static func ask(attachPage: String? = nil) { HarmonyOutbox.post(.ask(attachPage: attachPage)) }

  /// Toggles `style` on the selection of the editor named `editor`.
  public static func applyTextStyle(_ style: PluginTextStyle, to editor: String) {
    HarmonyOutbox.post(.applyTextStyle(editor: editor, style: style))
  }

  /// Dismisses the keyboard.
  public static func dismissKeyboard() { HarmonyOutbox.post(.dismissKeyboard) }
}
