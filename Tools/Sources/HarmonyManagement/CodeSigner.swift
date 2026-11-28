import Foundation

/// Signs a bundle with `codesign`: with the given identity, or ad hoc.
public struct CodeSigner: Sendable {
  /// The signing identity, or nil to sign ad hoc.
  public var identity: String?

  /// Creates a signer; an empty identity means ad hoc.
  public init(identity: String?) {
    self.identity = identity?.isEmpty == true ? nil : identity
  }

  /// The `codesign` command that signs `bundle`.
  /// `deep` also signs the nested code (helpers, frameworks); a second,
  /// shallow pass gives the outer bundle alone its entitlements.
  public func command(signing bundle: URL, entitlements: URL? = nil, deep: Bool = true) -> Command {
    var arguments = ["--force"] + (deep ? ["--deep"] : []) + ["--sign", identity ?? "-"]
    if let entitlements {
      arguments += ["--entitlements", entitlements.path]
    }
    arguments.append(bundle.path)
    return Command(
      executable: "codesign",
      arguments: arguments
    )
  }

  /// The SHA-1 of the first valid "Apple Development" signing identity in the
  /// keychain, or nil when there is none.
  ///
  /// An ad hoc signature changes with every build, so the keychain treats
  /// each build as a new app and asks again for every item the app stored.
  /// A real identity keeps the app the same app across builds. The hash, not
  /// the name, names it: one account can hold several certificates with the
  /// same name.
  ///
  /// - Throws: The error of running `security find-identity`.
  public static func developmentIdentity() async throws -> String? {
    let command = Command(executable: "security", arguments: ["find-identity", "-v", "-p", "codesigning"])
    return developmentIdentity(in: try await ProcessRunner.output(of: command))
  }

  /// The hash of the first "Apple Development" identity `security find-identity` listed.
  public static func developmentIdentity(in lines: [String]) -> String? {
    for line in lines where line.contains("\"Apple Development:") {
      let words = line.split(separator: " ")
      if words.count > 1, words[1].count == 40, words[1].allSatisfy(\.isHexDigit) { return String(words[1]) }
    }
    return nil
  }

  /// Signs `bundle`.
  public func teamIdentifier(of bundle: URL) async throws -> String? {
    let lines = try await ProcessRunner.output(
      of: Command(executable: "codesign", arguments: ["--display", "--verbose=4", bundle.path])
    )
    guard let line = lines.first(where: { $0.hasPrefix("TeamIdentifier=") }) else { return nil }
    let identifier = String(line.dropFirst("TeamIdentifier=".count))
    return identifier == "not set" ? nil : identifier
  }

  /// Signs `bundle`, optionally attaching the supplied entitlements.
  public func sign(_ bundle: URL, entitlements: URL? = nil, deep: Bool = true, console: Console) async throws {
    console("mac: codesign (\(identity ?? "ad hoc"))")
    try await ProcessRunner.stream(command(signing: bundle, entitlements: entitlements, deep: deep), to: console)
  }
}
