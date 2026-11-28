import Foundation
import HarmonyCore
import SwiftUI

/// A page's icon: its emoji, or the symbol it names, or a plain page
/// symbol when it has none (docs/PAGES.md: `icon` is an emoji or a symbol
/// name).
struct PaperPageIcon: View {
  let icon: String?
  var size: CGFloat = 17

  var body: some View {
    Group {
      if let icon, Self.isSymbolName(icon) {
        Image(systemName: icon)
          .font(.system(size: size * 0.9))
          .foregroundStyle(.secondary)
      } else if let icon, !icon.isEmpty {
        Text(icon).font(.system(size: size))
      } else {
        Image(systemName: "doc.text")
          .font(.system(size: size * 0.9))
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: size * 1.35, height: size * 1.35)
    .accessibilityHidden(true)
  }

  /// Whether `icon` names a symbol (letters, digits and dots) rather than
  /// being an emoji.
  static func isSymbolName(_ icon: String) -> Bool {
    !icon.isEmpty && icon.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == ".") }
  }
}
