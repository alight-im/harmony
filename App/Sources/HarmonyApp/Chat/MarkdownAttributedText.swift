import Logging
import SwiftUI

#if os(iOS)
  import UIKit

  /// Markdown prose as attributed text, styled like the markdown theme.
  @MainActor
  enum MarkdownAttributedText {
    private static let bodySize = ChatTypography.bodySize
    private static let cache = RenderingCache<String, NSAttributedString>(count: 128, bytes: 3 * 1024 * 1024)

    static func releaseMemory() { cache.removeAll() }
    private static let logger = Logger(label: "harmony.markdown")
    private static let linkDetector: NSDataDetector? = {
      do {
        return try NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
      } catch {
        logger.error("could not make the link detector; plain links stay plain", metadata: ["error": "\(error)"])
        return nil
      }
    }()

    static func build(_ markdown: String) -> NSAttributedString {
      if let cached = cache[markdown] {
        return cached
      }
      #if DEBUG
        let built = FrameTimingLog.shared.measure("markdown") { render(markdown) }
      #else
        let built = render(markdown)
      #endif
      // Include the source string and an allowance for styles and runs.
      cache.insert(built, for: markdown, cost: 512 + markdown.utf8.count + built.length * 16)
      return built
    }

    private static func render(_ markdown: String) -> NSAttributedString {
      let body = UIFont.systemFont(ofSize: bodySize)
      let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)
      let parsed: AttributedString
      do {
        parsed = try AttributedString(markdown: markdown, options: options)
      } catch {
        logger.error("could not parse markdown; showing it as plain text", metadata: ["error": "\(error)"])
        return NSAttributedString(
          string: markdown, attributes: [.font: body, .foregroundColor: UIColor.label])
      }

      let result = NSMutableAttributedString()
      var blockId: Int?
      var listItemId: Int?
      var wasInList = false
      var style = NSParagraphStyle()
      for run in parsed.runs {
        let components = run.presentationIntent?.components ?? []
        let id = components.first?.identity ?? -1
        if id != blockId {
          let item = components.first { if case .listItem = $0.kind { true } else { false } }
          let marker = item.flatMap { $0.identity != listItemId ? listMarker(item: $0, in: components) : nil }
          if result.length > 0 {
            // The newline ends the previous paragraph, so it takes that style.
            result.append(NSAttributedString(string: "\n", attributes: [.font: body, .paragraphStyle: style]))
          }
          style = paragraphStyle(
            for: components, first: result.length == 0, tight: item != nil && wasInList,
            marked: marker != nil)
          if let marker {
            listItemId = item?.identity
            result.append(
              NSAttributedString(
                string: marker,
                attributes: [
                  .font: body, .foregroundColor: UIColor.label, .paragraphStyle: style,
                ]))
          }
          blockId = id
          wasInList = item != nil
        }
        if components.contains(where: { $0.kind == .thematicBreak }) {
          continue
        }
        var attributes: [NSAttributedString.Key: Any] = [
          .font: font(for: run, in: components),
          .foregroundColor: components.contains { $0.kind == .blockQuote }
            ? UIColor.secondaryLabel : UIColor.label,
          .paragraphStyle: style,
        ]
        let inline = run.inlinePresentationIntent ?? []
        if inline.contains(.code) {
          attributes[.backgroundColor] = UIColor.tertiarySystemFill
        }
        if inline.contains(.strikethrough) {
          attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link = run.link {
          attributes[.link] = link
        }
        result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
      }
      detectLinks(in: result)
      return result
    }

    private static func listMarker(
      item: PresentationIntent.IntentType, in components: [PresentationIntent.IntentType]
    ) -> String {
      guard case .listItem(let ordinal) = item.kind else { return "" }
      let ordered = components.first { $0.kind == .orderedList || $0.kind == .unorderedList }?.kind == .orderedList
      return ordered ? "\(ordinal).\t" : "•\t"
    }

    private static func paragraphStyle(
      for components: [PresentationIntent.IntentType], first: Bool, tight: Bool, marked: Bool
    ) -> NSParagraphStyle {
      let style = NSMutableParagraphStyle()
      style.lineSpacing = ChatTypography.lineSpacing
      let heading = components.contains { if case .header = $0.kind { true } else { false } }
      style.paragraphSpacingBefore =
        first ? 0
        : tight ? ChatTypography.listItemSpacing
        : heading ? ChatTypography.headingSpacing : ChatTypography.paragraphSpacing
      let depth = components.filter { $0.kind == .orderedList || $0.kind == .unorderedList }.count
      let quote: CGFloat = components.contains { $0.kind == .blockQuote } ? 16 : 0
      let indent = CGFloat(depth) * 24 + quote
      style.headIndent = indent
      style.firstLineHeadIndent = marked ? max(quote, indent - 20) : indent
      if depth > 0 {
        style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        style.defaultTabInterval = 24
      }
      return style
    }

    private static func font(
      for run: AttributedString.Runs.Run, in components: [PresentationIntent.IntentType]
    ) -> UIFont {
      let inline = run.inlinePresentationIntent ?? []
      var base: UIFont
      if inline.contains(.code) || components.contains(where: { if case .codeBlock = $0.kind { true } else { false } })
      {
        base = .monospacedSystemFont(ofSize: bodySize - 1, weight: .regular)
      } else if let level = components.lazy.compactMap({ component -> Int? in
        if case .header(let level) = component.kind { level } else { nil }
      }).first {
        let size = ChatTypography.headingSizes[min(max(level, 1), 6) - 1]
        base = .systemFont(ofSize: size, weight: level >= 5 ? .semibold : .bold)
      } else {
        base = .systemFont(ofSize: bodySize)
      }
      var traits = base.fontDescriptor.symbolicTraits
      if inline.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
      if inline.contains(.emphasized) || components.contains(where: { $0.kind == .blockQuote }) {
        traits.insert(.traitItalic)
      }
      guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
      return UIFont(descriptor: descriptor, size: base.pointSize)
    }

    /// Links written as plain text, like "apple.com/music", outside code.
    private static func detectLinks(in text: NSMutableAttributedString) {
      guard let linkDetector else { return }
      let whole = NSRange(location: 0, length: text.length)
      for match in linkDetector.matches(in: text.string, range: whole) {
        guard let url = match.url else { continue }
        var taken = false
        text.enumerateAttributes(in: match.range) { attributes, _, stop in
          if attributes[.link] != nil || attributes[.backgroundColor] != nil {
            taken = true
            stop.pointee = true
          }
        }
        if !taken {
          text.addAttribute(.link, value: url, range: match.range)
        }
      }
    }
  }
#endif
