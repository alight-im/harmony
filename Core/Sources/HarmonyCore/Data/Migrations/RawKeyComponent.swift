import KwiftDB

/// One parsed key component.
enum RawKeyComponent: Sendable, Equatable {
  case null
  case falseValue
  case trueValue
  case number(RawKeyNumber)
  case zero
  case text(String)
  case blob
}
