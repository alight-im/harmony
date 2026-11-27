#if os(macOS) || os(Linux)
import Foundation

/// Names one App module the host keeps parsed: a component (the HSR plugin
/// or the Helper) of the `.hsr` file at one path.
public struct HSRPluginModuleKey: Hashable, Sendable {
  /// The App's `.hsr` file, standardized.
  public let file: URL
  /// Which of the file's modules.
  public let component: HSRPluginComponent

  public init(file: URL, component: HSRPluginComponent) {
    self.file = file.standardizedFileURL
    self.component = component
  }
}
#endif
