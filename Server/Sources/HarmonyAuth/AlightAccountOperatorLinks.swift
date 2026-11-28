import Foundation

/// The links the operator names in `HARMONY_ACCOUNT_LINKS`: Alight Account
/// subjects and the existing Harmony accounts they sign in as, written once
/// at start (docs/DATA.md, Sign-in).
///
/// The list is `subject=owner` pairs separated by commas, such as
/// `8a1b…=user_3Jlmy…`.
public struct AlightAccountOperatorLinks: Sendable, Equatable {
  /// Each subject and the account it signs in as.
  public let links: [Pair]

  public struct Pair: Sendable, Equatable {
    public let subject: String
    public let owner: String
  }

  /// The pairs `text` lists; nil when one is malformed or a subject repeats.
  public init?(_ text: String) {
    var pairs: [Pair] = []
    for item in text.split(separator: ",") {
      let parts = item.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 2, Self.isID(parts[0]), Self.isID(parts[1]),
        !pairs.contains(where: { $0.subject == parts[0] })
      else { return nil }
      pairs.append(Pair(subject: parts[0], owner: parts[1]))
    }
    guard !pairs.isEmpty else { return nil }
    links = pairs
  }

  /// Subjects and account ids: letters, digits, `_` and `-`, 1–128 long.
  private static func isID(_ text: String) -> Bool {
    (1...128).contains(text.count)
      && text.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "_" || $0 == "-" }
  }
}
