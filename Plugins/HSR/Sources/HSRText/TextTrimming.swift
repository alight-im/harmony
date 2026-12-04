/// The whitespace trimming HSR's plugins need, written with the standard
/// library alone: `trimmingCharacters(in:)` and `CharacterSet` are full
/// Foundation's, and linking it puts ICU's tens of megabytes into every
/// App's module. It trims the same Unicode scalars those sets hold.
extension StringProtocol {
  /// Without the spaces and tabs at either end, as
  /// `trimmingCharacters(in: .whitespaces)`.
  public func trimmingWhitespace() -> String {
    trimmingScalars(where: isHorizontalSpace)
  }

  /// Without the spaces, tabs and line breaks at either end, as
  /// `trimmingCharacters(in: .whitespacesAndNewlines)`.
  public func trimmingWhitespaceAndNewlines() -> String {
    trimmingScalars { isHorizontalSpace($0) || isLineBreak($0) }
  }

  private func trimmingScalars(where isTrimmed: (Unicode.Scalar) -> Bool) -> String {
    var scalars = Substring(self).unicodeScalars
    while let first = scalars.first, isTrimmed(first) { scalars.removeFirst() }
    while let last = scalars.last, isTrimmed(last) { scalars.removeLast() }
    return String(scalars)
  }
}

/// A space separator, a tab or the zero width space.
private func isHorizontalSpace(_ scalar: Unicode.Scalar) -> Bool {
  scalar == "\t" || scalar == "\u{200B}" || scalar.properties.generalCategory == .spaceSeparator
}

/// LF, vertical tab, form feed, CR, next line, and the line and paragraph
/// separators.
private func isLineBreak(_ scalar: Unicode.Scalar) -> Bool {
  switch scalar.value {
  case 0x0A...0x0D, 0x85, 0x2028, 0x2029: true
  default: false
  }
}
