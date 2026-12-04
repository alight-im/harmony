import SwiftUI

#if os(iOS)
  import UIKit

  /// Read-only text that selects like the rest of iOS.
  ///
  /// Drawn with TextKit 1, and measured by a second text view set up the same
  /// way, so the height the row gets is the height the text draws at. The
  /// view's own answer depended on its state at the moment it was asked, and
  /// TextKit 2 lays out lazily, so rows changed height after they showed.
  struct SelectableText: UIViewRepresentable {
    let text: NSAttributedString

    static func releaseMemory() { TextHeights.releaseMemory() }

    func makeUIView(context: Context) -> UITextView {
      let view = SelectableText.makeTextView()
      view.isSelectable = true
      view.linkTextAttributes = [
        .foregroundColor: UIColor.label,
        .underlineStyle: NSUnderlineStyle.single.rawValue,
      ]
      view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
      view.attributedText = text
      return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
      if !view.attributedText.isEqual(to: text) {
        view.attributedText = text
      }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
      guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
      return CGSize(width: width, height: TextHeights.height(of: text, width: width))
    }

    static func makeTextView() -> UITextView {
      let view = UITextView(usingTextLayoutManager: false)
      view.isEditable = false
      view.isScrollEnabled = false
      view.backgroundColor = .clear
      view.textContainerInset = .zero
      view.textContainer.lineFragmentPadding = 0
      return view
    }
  }

  /// Heights of text as `SelectableText` draws it, by text and width.
  @MainActor
  private enum TextHeights {
    private static let cache = RenderingCache<String, CGFloat>(count: 256, bytes: 512 * 1024)

    static func releaseMemory() {
      cache.removeAll()
      sizer.attributedText = nil
    }

    private static let sizer = SelectableText.makeTextView()

    static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
      let key = "\(Int((width * 4).rounded()))|\(text.string)"
      if let cached = cache[key] {
        return cached
      }
      #if DEBUG
        let height = FrameTimingLog.shared.measure("text-size") {
          sizer.attributedText = text
          return ceil(sizer.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
      #else
        sizer.attributedText = text
        let height = ceil(sizer.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
      #endif
      cache.insert(height, for: key, cost: 64 + key.utf8.count)
      return height
    }
  }
#endif
