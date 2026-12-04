import Testing

/// A change to a test token's claims.
struct Claims: Sendable, CustomTestStringConvertible {
  let change: @Sendable (inout [String: any Sendable]) -> Void
  let testDescription: String

  static func edit(_ change: @escaping @Sendable (inout [String: any Sendable]) -> Void, _ label: String = #function) -> Claims {
    Claims(change: change, testDescription: label)
  }

  func apply(to claims: [String: any Sendable]) -> [String: any Sendable] {
    var claims = claims
    change(&claims)
    return claims
  }
}
