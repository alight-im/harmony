/// Why ``AppPublisher`` could not change a published App.
public enum AppPublisherError: Error, CustomStringConvertible {
  /// The App's description on the box could not be read: it is not
  /// published, or the box answered something other than its bytes.
  case unreadableDescription(String)

  public var description: String {
    switch self {
    case .unreadableDescription(let app): "Could not read \(app)'s published description; is it published?"
    }
  }
}
