/// How `build` and `deploy` compile: debug by default, since it builds far
/// faster; release when asked.
public enum BuildConfiguration: String, CaseIterable, Sendable {
  /// No optimization; `.build/debug`, `Debug-iphoneos`.
  case debug
  /// Optimized; `.build/release`, `Release-iphoneos`.
  case release

  /// The name Xcode-style product folders use, such as `Debug-iphoneos`.
  var productFolderName: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
