import KwiftDB

/// A number component as raw key bytes carry it.
struct RawKeyNumber: Sendable, Equatable {
  /// The biased exponent exactly as stored, before any sign complement.
  var biasedStored: UInt16
  /// The significant digits, one ASCII byte each already decoded to 0-9 text.
  var digits: String
  /// Whether the component is a negative number.
  var negative: Bool

  /// The digits-left exponent under the specification reading of the bytes.
  var specExponent: Int { Int(biasedStored) - 32_768 }

  /// The integer the component holds under the specification reading, when it
  /// is a positive integer.
  var specInteger: Int? { integer(exponentLeft: 0) }

  /// The integer the component holds under the legacy reading: its writer
  /// stored the exponent one lower, so the value it meant reads with the
  /// decimal point one digit further right.
  var legacyInteger: Int? { integer(exponentLeft: 1) }

  /// The positive integer the digits hold with the decimal point
  /// `exponentLeft` places further right than the specification reading.
  private func integer(exponentLeft: Int) -> Int? {
    let exponent = specExponent + exponentLeft
    guard !negative, digits.allSatisfy({ $0.isNumber }), exponent >= digits.count else { return nil }
    return Int(digits + String(repeating: "0", count: exponent - digits.count))
  }
}
