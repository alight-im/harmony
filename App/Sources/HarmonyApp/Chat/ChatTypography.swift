import SwiftUI

/// Body text metrics shared by user messages and assistant replies, and by
/// both Markdown renderers (the attributed-text one and the SwiftUI one), so
/// a reply reads the same wherever it is drawn.
///
/// 17 pt is the iOS body size; the spacing gives about a 24 pt line pitch and
/// a clear break between paragraphs, the airy rhythm of Apple's and the big
/// chat apps' reading text, not the tight default of a label.
enum ChatTypography {
  static let bodySize: CGFloat = 17
  static let headingSizes: [CGFloat] = [24, 21, 19, 18, 17, 16]
  /// Extra space between the lines of one paragraph.
  static let lineSpacing: CGFloat = 4
  /// Space between paragraphs.
  static let paragraphSpacing: CGFloat = 16
  /// Space above a heading that follows other text.
  static let headingSpacing: CGFloat = 22
  /// Space between the items of a list.
  static let listItemSpacing: CGFloat = 6
}
