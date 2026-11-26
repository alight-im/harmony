/// Where the tool writes what it tells the user.
///
/// Injectable so tests can capture the messages instead of printing them.
public struct Console: Sendable {
  /// Writes one line of normal output.
  public var write: @Sendable (String) -> Void

  /// Creates a console that sends lines to `write`.
  public init(write: @escaping @Sendable (String) -> Void) {
    self.write = write
  }

  /// A console that prints to standard output.
  public static let standard = Console { print($0) }

  /// A console that discards everything.
  public static let silent = Console { _ in }

  /// Writes `line`.
  public func callAsFunction(_ line: String) {
    write(line)
  }
}
