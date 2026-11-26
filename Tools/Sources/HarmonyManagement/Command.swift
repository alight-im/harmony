import Foundation

/// An external program to run.
public struct Command: Sendable, Equatable {
  /// A program name looked up on `PATH`, or a path.
  public var executable: String
  /// The arguments, not including the program name.
  public var arguments: [String]
  /// The working directory; the caller's when nil.
  public var directory: URL?
  /// Variables added to (or replacing ones in) the inherited environment.
  public var environment: [String: String]
  /// Whether the program shares the terminal (for prompts) instead of having
  /// its output captured.
  public var inheritsTerminal: Bool

  /// Creates a command.
  public init(
    executable: String,
    arguments: [String] = [],
    directory: URL? = nil,
    environment: [String: String] = [:],
    inheritsTerminal: Bool = false
  ) {
    self.executable = executable
    self.arguments = arguments
    self.directory = directory
    self.environment = environment
    self.inheritsTerminal = inheritsTerminal
  }

  /// `swift` with `arguments`, from Xcode's toolchain (`xcrun swift`): the
  /// Apple apps need its SwiftUI cross-import overlays (PhotosUI,
  /// AuthenticationServices), which a toolchain first on `PATH`, such as
  /// swiftly's, does not load.
  public static func xcodeSwift(_ arguments: [String], directory: URL? = nil) -> Command {
    Command(executable: "xcrun", arguments: ["swift"] + arguments, directory: directory)
  }

  /// The command as a user would type it, for messages.
  public var display: String {
    ([URL(fileURLWithPath: executable).lastPathComponent] + arguments).joined(separator: " ")
  }
}
