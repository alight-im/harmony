import Foundation
import HarmonyCore
import SwiftUI

#if canImport(UIKit)
  import UIKit

  typealias PaperPlatformFont = UIFont
  typealias PaperPlatformColor = UIColor
#else
  import AppKit

  typealias PaperPlatformFont = NSFont
  typealias PaperPlatformColor = NSColor
#endif

/// How one block's text looks in its text view: the kind's text style, and
/// a done to-do's strike and dimming (PAPER.md, Blocks).
struct PaperTextAppearance: Equatable {
  var kind: PageBlockKind
  var isDone: Bool

  init(line: PaperLine) {
    kind = line.kind
    isDone = line.kind == .todo && line.checked == true
  }
}

/// Converts between a block's inline Markdown and the attributed text its
/// native text view edits: each style is drawn as it looks (bold, italic,
/// underline, strikethrough, a monospaced code or math face, a tinted
/// link), and every run also carries its styles and link under Paper's own
/// keys, so reading the text back never guesses from fonts.
@MainActor
enum PaperAttributedText {
  static let stylesKey = NSAttributedString.Key("harmony.paper.styles")
  static let linkKey = NSAttributedString.Key("harmony.paper.link")

  /// The attributed text of `markdown`.
  static func attributed(_ markdown: String, appearance: PaperTextAppearance) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for run in PaperInlineMarkdown.runs(markdown) {
      result.append(NSAttributedString(string: run.text, attributes: attributes(run.styles, link: run.link, appearance)))
    }
    return result
  }

  /// The Markdown of `text`.
  static func markdown(_ text: NSAttributedString) -> String {
    PaperInlineMarkdown.markdown(runs(text))
  }

  /// The runs of `text`, read from Paper's keys.
  static func runs(_ text: NSAttributedString) -> [PaperInlineMarkdown.Run] {
    var runs: [PaperInlineMarkdown.Run] = []
    text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
      let styles = styles(in: attributes)
      let link = styles.contains(.link) ? attributes[linkKey] as? String : nil
      let piece = text.attributedSubstring(from: range).string
      if let last = runs.last, last.styles == styles, last.link == link {
        runs[runs.count - 1].text += piece
      } else {
        runs.append(PaperInlineMarkdown.Run(text: piece, styles: styles, link: link))
      }
    }
    return runs
  }

  static func styles(in attributes: [NSAttributedString.Key: Any]) -> Set<PaperTextStyle> {
    let names = (attributes[stylesKey] as? String ?? "").split(separator: ",")
    return Set(names.compactMap { PaperTextStyle(rawValue: String($0)) })
  }

  /// The styles every character of `range` has; for an empty range, those
  /// of the character before it.
  static func styles(of text: NSAttributedString, in range: NSRange) -> Set<PaperTextStyle> {
    guard text.length > 0 else { return [] }
    if range.length == 0 {
      let at = max(0, min(range.location - 1, text.length - 1))
      return styles(in: text.attributes(at: at, effectiveRange: nil))
    }
    var common: Set<PaperTextStyle>?
    text.enumerateAttributes(in: range) { attributes, _, _ in
      let found = styles(in: attributes)
      common = common.map { $0.intersection(found) } ?? found
    }
    return common ?? []
  }

  /// The page a mention at `location` links to (PAPER.md, Editing: Mention).
  static func mentionedPage(in text: NSAttributedString, at location: Int) -> String? {
    guard text.length > 0 else { return nil }
    let at = max(0, min(location == text.length ? location - 1 : location, text.length - 1))
    guard let link = text.attributes(at: at, effectiveRange: nil)[linkKey] as? String,
      link.hasPrefix(PaperMention.scheme)
    else { return nil }
    return String(link.dropFirst(PaperMention.scheme.count))
  }

  /// `text` with `style` added to `range` when some of it lacks the style,
  /// else removed from all of it.
  static func toggling(
    _ style: PaperTextStyle, in range: NSRange, of text: NSAttributedString, appearance: PaperTextAppearance,
    link: String? = nil
  ) -> NSAttributedString {
    let selected = runs(text.attributedSubstring(from: range))
    let adding = !selected.allSatisfy { $0.styles.contains(style) } || style == .link
    let restyled = selected.map { run in
      var run = run
      if adding {
        run.styles.insert(style)
        if style.isVerbatim { run.styles.subtract([.bold, .italic, style == .code ? .math : .code]) }
        if style == .link { run.link = link }
      } else {
        run.styles.remove(style)
        if style == .link { run.link = nil }
      }
      return run
    }
    let result = NSMutableAttributedString(attributedString: text)
    let replacement = NSMutableAttributedString()
    for run in restyled {
      replacement.append(NSAttributedString(string: run.text, attributes: attributes(run.styles, link: run.link, appearance)))
    }
    result.replaceCharacters(in: range, with: replacement)
    return result
  }

  // MARK: Attributes

  /// The attributes of text with `styles` in a block of `appearance`.
  static func attributes(
    _ styles: Set<PaperTextStyle>, link: String?, _ appearance: PaperTextAppearance
  ) -> [NSAttributedString.Key: Any] {
    let base = baseFont(appearance)
    var font = base
    if styles.contains(.code) || styles.contains(.math) {
      font = .monospacedSystemFont(ofSize: base.pointSize * 0.9, weight: appearance.kind.paperIsBold ? .semibold : .regular)
    }
    font = withTraits(font, bold: styles.contains(.bold), italic: styles.contains(.italic))
    var attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: appearance.isDone ? PaperPlatformColor.paperSecondaryLabel : PaperPlatformColor.paperLabel,
      stylesKey: styles.map(\.rawValue).sorted().joined(separator: ","),
    ]
    if styles.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
    if styles.contains(.strikethrough) || appearance.isDone {
      attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
    }
    if styles.contains(.code) { attributes[.backgroundColor] = PaperPlatformColor.paperCodeBackground }
    if styles.contains(.math) { attributes[.foregroundColor] = PaperPlatformColor.paperMath }
    if styles.contains(.link) {
      attributes[.foregroundColor] = PaperPlatformColor.paperLink
      attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
      attributes[.underlineColor] = PaperPlatformColor.paperLink.withAlphaComponent(0.4)
      if let link { attributes[linkKey] = link }
    }
    return attributes
  }

  /// The plain text font of a block of `appearance`.
  static func baseFont(_ appearance: PaperTextAppearance) -> PaperPlatformFont {
    let font = PaperPlatformFont.preferredFont(forTextStyle: platformStyle(appearance.kind.paperTextStyle))
    return withTraits(font, bold: appearance.kind.paperIsBold, italic: appearance.kind == .quote)
  }

  private static func withTraits(_ font: PaperPlatformFont, bold: Bool, italic: Bool) -> PaperPlatformFont {
    #if canImport(UIKit)
      var traits = font.fontDescriptor.symbolicTraits
      if bold { traits.insert(.traitBold) }
      if italic { traits.insert(.traitItalic) }
      guard traits != font.fontDescriptor.symbolicTraits,
        let descriptor = font.fontDescriptor.withSymbolicTraits(traits)
      else { return font }
      return UIFont(descriptor: descriptor, size: font.pointSize)
    #else
      var traits = font.fontDescriptor.symbolicTraits
      if bold { traits.insert(.bold) }
      if italic { traits.insert(.italic) }
      guard traits != font.fontDescriptor.symbolicTraits else { return font }
      return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
    #endif
  }

  private static func platformStyle(_ style: Font.TextStyle) -> PaperPlatformFont.TextStyle {
    switch style {
    case .title: .title1
    case .title2: .title2
    case .title3: .title3
    case .headline: .headline
    default: .body
    }
  }
}

/// A mention's link target: `paper://<page id>` (PAPER.md, Editing).
enum PaperMention {
  static let scheme = "paper://"

  static func link(to page: String) -> String { scheme + page }
}

extension PaperPlatformColor {
  static var paperLabel: PaperPlatformColor {
    #if canImport(UIKit)
      .label
    #else
      .labelColor
    #endif
  }

  static var paperSecondaryLabel: PaperPlatformColor {
    #if canImport(UIKit)
      .secondaryLabel
    #else
      .secondaryLabelColor
    #endif
  }

  static var paperLink: PaperPlatformColor {
    #if canImport(UIKit)
      .link
    #else
      .linkColor
    #endif
  }

  static var paperMath: PaperPlatformColor { .systemIndigo }

  static var paperCodeBackground: PaperPlatformColor {
    paperLabel.withAlphaComponent(0.08)
  }
}
