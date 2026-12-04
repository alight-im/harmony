/// Why an outside identity provider's published key set could not be read.
public enum KeySetError: Error, Sendable, Equatable {
  /// The key set URL answered something other than 200; nil when the answer
  /// was not HTTP.
  case unexpectedStatus(Int?)
  /// An RSA key lacks its key id, modulus or exponent.
  case incompleteKey(id: String?)
}
