import Foundation
import HarmonyCore
import SwiftUI

/// A page's icon: its emoji or the symbol it names, and nothing at all for
/// a page without one, so only pages someone gave an icon show one
/// (PAPER.md, Home; docs/PAGES.md: `icon` is an emoji or a symbol name).
struct PaperPageIcon: View {
  let icon: String?
  var size: CGFloat = 17

  var body: some View {
    if let icon, !icon.isEmpty {
      Group {
        if Self.isSymbolName(icon) {
          Image(systemName: icon)
            .font(.system(size: size * 0.9))
            .foregroundStyle(.secondary)
        } else {
          Text(icon).font(.system(size: size))
        }
      }
      .frame(width: size * 1.35, height: size * 1.35)
      .accessibilityHidden(true)
    }
  }

  /// Whether `icon` names a symbol (letters, digits and dots) rather than
  /// being an emoji.
  static func isSymbolName(_ icon: String) -> Bool {
    !icon.isEmpty && icon.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }
  }
}
