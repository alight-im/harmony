import KwiftBundle
import KwiftBundleApple

/// The iOS app as KwiftBundle packages it: its identity, what it asks for
/// and its entitlements, in Swift; the `Info.plist` and entitlements are
/// generated from this, never written by hand.
public enum HarmonyiOSApp {
  /// The bundle identifier.
  public static let identifier = "im.alight.harmony"
  /// The app package's library product whose target holds the iOS `@main`.
  public static let product = "HarmonyiOS"
  /// The lowest iOS version, as the app package declares.
  public static let minimumOS = "27.0"
  /// The Apple team whose keychain groups the app uses.
  static let team = "F3U5976KWH"

  /// The app at `version`.
  public static func description(version: AppVersion) -> AppDescription {
    AppDescription(
      identifier: identifier,
      name: product,
      displayName: "Harmony",
      version: BundleVersion(marketing: version.version, build: version.build),
      executable: ExecutableProduct(product: product, kind: .library),
      permissions: [
        Permission(.camera, reason: "Harmony takes the photos you attach to a message."),
        Permission(.microphone, reason: "Harmony listens while you dictate a message."),
        Permission(.photoLibraryAdd, reason: "Harmony adds the pictures you download to your photo library."),
        Permission(.photoLibrary, reason: "Harmony accesses your photo library so you can attach photos to messages."),
        Permission(.speechRecognition, reason: "Harmony turns what you dictate into text."),
      ],
      // Alight Account's sign-in returns to `alight.<bundle identifier>`.
      urlSchemes: [URLScheme(name: identifier, schemes: ["alight.\(identifier)"])],
      formFactors: [.phone, .tablet],
      launch: LaunchSettings(phoneOrientations: [.portrait], tabletOrientations: Orientation.allCases)
    )
  }

  /// The entitlements: the app's own keychain group first (its default), then
  /// the Alight Account group every Alight app of the team shares. A build
  /// signed again by another team falls back to its own group (Alight Account
  /// decides).
  public static let entitlements = PropertyListValue.dictionary([
    "keychain-access-groups": .array([.string("\(team).\(identifier)"), .string("\(team).im.alight.account")])
  ])

  /// Apple's packaging options.
  public static let appleOptions = AppleOptions(minimumOS: minimumOS, entitlements: entitlements)
}
