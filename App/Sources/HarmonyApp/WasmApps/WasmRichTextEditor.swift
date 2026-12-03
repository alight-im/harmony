// An unfinished feature: the rich-text editor for Harmony Apps (ALIGHT.md,
// Editing). It needs `PluginTextStyle`, which isn't built yet, so it compiles
// only with `-D HARMONY_RICH_TEXT_EDITOR`.
#if HARMONY_RICH_TEXT_EDITOR
import HarmonyPluginWire
import SwiftUI

#if canImport(UIKit)
  import UIKit

  /// An App's rich-text editor (ALIGHT.md, Editing): a native text view over
  /// the block's inline Markdown, which reports each change as Markdown and
  /// applies the styles the App asks for to its selection.
  struct WasmRichTextEditor: UIViewRepresentable {
    let markdown: String
    let prompt: String
    let editor: String
    let size: Double
    let weight: Double
    let host: WasmAppHost
    let changed: (String) -> Void

    func makeCoordinator() -> WasmRichTextCoordinator { WasmRichTextCoordinator() }

    func makeUIView(context: Context) -> UITextView {
      let view = UITextView()
      view.backgroundColor = .clear
      view.isScrollEnabled = false
      view.textContainerInset = .zero
      view.textContainer.lineFragmentPadding = 0
      view.delegate = context.coordinator
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
      let coordinator = context.coordinator
      coordinator.editor = editor
      coordinator.host = host
      coordinator.changed = changed
      coordinator.base = Self.font(size: size, weight: weight)
      coordinator.prompt = prompt
      host.register(editor: editor, coordinator)
      // The App's text wins unless it is what this view last reported.
      if markdown != coordinator.lastMarkdown {
        coordinator.lastMarkdown = markdown
        view.attributedText = coordinator.attributed(InlineMarkdownCodec.runs(markdown))
      }
      coordinator.showPrompt(in: view)
      if host.dismissals != coordinator.seenDismissals {
        coordinator.seenDismissals = host.dismissals
        view.resignFirstResponder()
      }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
      let width = proposal.width ?? 320
      let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
      return CGSize(width: width, height: fitted.height)
    }

    static func font(size: Double, weight: Double) -> UIFont {
      let weight: UIFont.Weight =
        switch weight {
        case ..<(-0.5): .light
        case ..<0.15: .regular
        case ..<0.35: .medium
        case ..<0.5: .semibold
        default: .bold
        }
      return .systemFont(ofSize: size, weight: weight)
    }
  }

  /// Keeps one editor's styles and talks to its App.
  @MainActor
  final class WasmRichTextCoordinator: NSObject, UITextViewDelegate {
    var editor = ""
    var prompt = ""
    var base = UIFont.preferredFont(forTextStyle: .body)
    var lastMarkdown: String?
    var seenDismissals = 0
    weak var host: WasmAppHost?
    weak var view: UITextView?
    var changed: (String) -> Void = { _ in }

    private static let stylesKey = NSAttributedString.Key("harmony.styles")
    private static let linkKey = NSAttributedString.Key("harmony.link")

    // MARK: Runs and attributed text

    func attributed(_ runs: [InlineMarkdownCodec.Run]) -> NSAttributedString {
      let result = NSMutableAttributedString()
      for run in runs {
        result.append(NSAttributedString(string: run.text, attributes: attributes(run.styles, link: run.link)))
      }
      return result
    }

    private func attributes(_ styles: Set<PluginTextStyle>, link: String?) -> [NSAttributedString.Key: Any] {
      var traits: UIFontDescriptor.SymbolicTraits = []
      if styles.contains(.bold) { traits.insert(.traitBold) }
      if styles.contains(.italic) { traits.insert(.traitItalic) }
      var font = base
      if styles.contains(.code) || styles.contains(.math) {
        font = .monospacedSystemFont(ofSize: base.pointSize * 0.92, weight: .regular)
      }
      if !traits.isEmpty, let descriptor = font.fontDescriptor.withSymbolicTraits(
        font.fontDescriptor.symbolicTraits.union(traits))
      {
        font = UIFont(descriptor: descriptor, size: font.pointSize)
      }
      var attributes: [NSAttributedString.Key: Any] = [
        .font: font, .foregroundColor: UIColor.label,
        Self.stylesKey: styles.map(\.rawValue).sorted().joined(separator: ","),
      ]
      if styles.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
      if styles.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
      if styles.contains(.code) || styles.contains(.math) {
        attributes[.backgroundColor] = UIColor.secondarySystemFill
      }
      if styles.contains(.link) {
        attributes[.foregroundColor] = UIColor.link
        attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        if let link { attributes[Self.linkKey] = link }
      }
      return attributes
    }

    private func runs(of text: NSAttributedString) -> [InlineMarkdownCodec.Run] {
      var runs: [InlineMarkdownCodec.Run] = []
      text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
        let names = (attributes[Self.stylesKey] as? String ?? "").split(separator: ",")
        let styles = Set(names.compactMap { PluginTextStyle(rawValue: String($0)) })
        let piece = text.attributedSubstring(from: range).string
        let link = attributes[Self.linkKey] as? String
        if let last = runs.last, last.styles == styles, last.link == link {
          runs[runs.count - 1].text += piece
        } else {
          runs.append(InlineMarkdownCodec.Run(text: piece, styles: styles, link: link))
        }
      }
      return runs
    }

    // MARK: Editing

    func textViewDidChange(_ view: UITextView) {
      let markdown = InlineMarkdownCodec.markdown(runs(of: view.attributedText))
      lastMarkdown = markdown
      showPrompt(in: view)
      changed(markdown)
    }

    func textViewDidBeginEditing(_ view: UITextView) {
      self.view = view
      host?.focusedEditor = editor
    }

    func textViewDidEndEditing(_ view: UITextView) {
      if host?.focusedEditor == editor { host?.focusedEditor = nil }
    }

    /// Toggles `style` on the selection, or for what is typed next when
    /// nothing is selected.
    func apply(_ style: PluginTextStyle) {
      guard let view else { return }
      let range = view.selectedRange
      if range.length == 0 {
        var styles = Set(((view.typingAttributes[Self.stylesKey] as? String) ?? "").split(separator: ",")
          .compactMap { PluginTextStyle(rawValue: String($0)) })
        if styles.contains(style) { styles.remove(style) } else { styles.insert(style) }
        view.typingAttributes = attributes(styles, link: nil)
        return
      }
      let text = NSMutableAttributedString(attributedString: view.attributedText)
      let selected = runs(of: text.attributedSubstring(from: range))
      let adding = !selected.allSatisfy { $0.styles.contains(style) }
      let restyled = selected.map { run in
        var run = run
        if adding { run.styles.insert(style) } else { run.styles.remove(style) }
        return run
      }
      text.replaceCharacters(in: range, with: attributed(restyled))
      view.attributedText = text
      view.selectedRange = range
      textViewDidChange(view)
    }

    /// Shows the prompt while the editor is empty and unfocused.
    func showPrompt(in view: UITextView) {
      guard view.attributedText.length == 0, !view.isFirstResponder else { return }
      view.attributedText = NSAttributedString(
        string: "", attributes: [.font: base, .foregroundColor: UIColor.placeholderText])
      view.accessibilityHint = prompt
    }
  }
#else
  /// On the Mac the editor edits the Markdown as plain text until the native
  /// rich editor is built there.
  struct WasmRichTextEditor: View {
    let markdown: String
    let prompt: String
    let editor: String
    let size: Double
    let weight: Double
    let host: WasmAppHost
    let changed: (String) -> Void

    var body: some View {
      WasmTextField(text: markdown, prompt: prompt, isSecure: false, write: changed)
        .font(.system(size: size, weight: weight > 0.35 ? .bold : .regular))
    }
  }

  @MainActor
  final class WasmRichTextCoordinator {
    func apply(_ style: PluginTextStyle) {}
  }
#endif
#endif
