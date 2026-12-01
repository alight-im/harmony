import SwiftUI

/// The type scale, tuned on the usage page to sit where Claude's does.
extension Font {
  /// Values beside a row title.
  static let harmonyValue = Font.system(size: 15)
  /// Secondary lines under a row, such as when a limit resets.
  static let harmonyDetail = Font.system(size: 13)
  /// Small status labels.
  static let harmonyTag = Font.system(size: 12.5)
}

extension Color {
  /// Progress under 80%, and from 80% on.
  static let harmonyProgress = Color(red: 0.25, green: 0.47, blue: 0.84)
  static let harmonyProgressHigh = Color(red: 0.93, green: 0.69, blue: 0.27)
}
