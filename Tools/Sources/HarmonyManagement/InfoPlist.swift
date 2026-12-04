import Foundation

/// The `Info.plist` of a Mac or Mac Catalyst app bundle, as typed values; the
/// XML is generated, never written by hand.
public struct InfoPlist: Encodable, Equatable, Sendable {
  /// The app runtime the bundle targets.
  public enum Platform: Equatable, Sendable {
    case macOS
    case macCatalyst
  }

  /// `CFBundleIdentifier`.
  public var bundleIdentifier: String
  /// `CFBundleName`, also the display name.
  public var name: String
  /// `CFBundleExecutable`: the file in `Contents/MacOS`.
  public var executable: String
  /// `CFBundleShortVersionString`.
  public var version: String
  /// `CFBundleVersion`.
  public var build: String
  /// `LSMinimumSystemVersion`.
  public var minimumSystemVersion: String
  /// The app runtime the generated bundle targets.
  public var platform: Platform

  /// Creates the plist values.
  public init(
    bundleIdentifier: String,
    name: String,
    executable: String,
    version: String = "1.0",
    build: String = "1",
    minimumSystemVersion: String = "27.0",
    platform: Platform = .macOS
  ) {
    self.bundleIdentifier = bundleIdentifier
    self.name = name
    self.executable = executable
    self.version = version
    self.build = build
    self.minimumSystemVersion = minimumSystemVersion
    self.platform = platform
  }

  enum CodingKeys: String, CodingKey {
    case bundleIdentifier = "CFBundleIdentifier"
    case name = "CFBundleName"
    case displayName = "CFBundleDisplayName"
    case executable = "CFBundleExecutable"
    case packageType = "CFBundlePackageType"
    case infoDictionaryVersion = "CFBundleInfoDictionaryVersion"
    case version = "CFBundleShortVersionString"
    case build = "CFBundleVersion"
    case minimumSystemVersion = "LSMinimumSystemVersion"
    case principalClass = "NSPrincipalClass"
    case highResolutionCapable = "NSHighResolutionCapable"
    case supportedPlatforms = "CFBundleSupportedPlatforms"
    case deviceFamily = "UIDeviceFamily"
    case minimumOSVersion = "MinimumOSVersion"
    case urlTypes = "CFBundleURLTypes"
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
    try container.encode(name, forKey: .name)
    try container.encode(name, forKey: .displayName)
    try container.encode(executable, forKey: .executable)
    try container.encode("APPL", forKey: .packageType)
    try container.encode("6.0", forKey: .infoDictionaryVersion)
    try container.encode(version, forKey: .version)
    try container.encode(build, forKey: .build)
    try container.encode(minimumSystemVersion, forKey: .minimumSystemVersion)
    try container.encode([PasskeyCallbackRegistration(bundleIdentifier: bundleIdentifier)], forKey: .urlTypes)
    switch platform {
    case .macOS:
      try container.encode("NSApplication", forKey: .principalClass)
      try container.encode(true, forKey: .highResolutionCapable)
    case .macCatalyst:
      try container.encode(["MacOSX"], forKey: .supportedPlatforms)
      // iPad fidelity (Scale Interface to Match iPad): no 6, which would be the Mac idiom.
      try container.encode([2], forKey: .deviceFamily)
      try container.encode(minimumSystemVersion, forKey: .minimumOSVersion)
      try container.encode("UIApplication", forKey: .principalClass)
    }
  }

  /// The plist as XML.
  public func xmlData() throws -> Data {
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    return try encoder.encode(self)
  }
}
