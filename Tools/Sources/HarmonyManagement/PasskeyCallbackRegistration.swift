/// Registers the bundle's callback for Alight Account's browser passkey exchange.
struct PasskeyCallbackRegistration: Encodable {
  private let role = "Editor"
  private let name: String
  private let schemes: [String]

  init(bundleIdentifier: String) {
    name = bundleIdentifier
    schemes = ["alight." + bundleIdentifier.lowercased()]
  }

  private enum CodingKeys: String, CodingKey {
    case role = "CFBundleTypeRole"
    case name = "CFBundleURLName"
    case schemes = "CFBundleURLSchemes"
  }

  /// Matches the typed plist encoding when included with xtool's mixed metadata.
  var propertyList: [String: Any] {
    [
      CodingKeys.role.rawValue: role,
      CodingKeys.name.rawValue: name,
      CodingKeys.schemes.rawValue: schemes,
    ]
  }
}
