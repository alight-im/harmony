import ArgumentParser

/// Something `build` and `deploy` can act on.
public enum BuildTarget: String, CaseIterable, Sendable, ExpressibleByArgument {
  /// `harmonyd`, the server.
  case server
  /// The macOS app.
  case mac
  /// The Mac Catalyst app.
  case catalyst
  /// The iOS app.
  case ios
}
