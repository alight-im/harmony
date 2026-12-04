import SwiftUI

/// Body text metrics shared by user messages and assistant replies, and by
/// both Markdown renderers (the attributed-text one and the SwiftUI one), so
/// a reply reads the same wherever it is drawn.
///
/// 16 pt with 3.5 pt line spacing gives a ~22.6 pt line pitch, matching the
/// exact body typography measured from the reference chat rendering.
enum ChatTypography {
  static let bodySize: CGFloat = 16
  static let headingSizes: [CGFloat] = [22, 20, 18, 17, 16, 15]
  /// Extra space between the lines of one paragraph.
  static let lineSpacing: CGFloat = 3.5
  /// Space between paragraphs.
  static let paragraphSpacing: CGFloat = 14
  /// Space above a heading that follows other text.
  static let headingSpacing: CGFloat = 20
  /// Space between the items of a list.
  static let listItemSpacing: CGFloat = 5
}
