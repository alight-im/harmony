import KwiftDB

/// A key migration 1 cannot place, described so a person can see why.
public struct KeyspaceUnresolvedKey: Sendable, Equatable {
  /// The key's bytes.
  public var key: [UInt8]
  /// Its components, numbers shown with both readings.
  public var components: String
  /// What the specification reading of its id names, if anything.
  public var specificationName: String?
  /// What the legacy reading of its id names, if anything.
  public var legacyName: String?
  /// A row's field names, in stored order; empty for other keys or a value
  /// that is not a document.
  public var fields: [String]
  /// The Harmony tables those fields fit exactly.
  public var fits: [String]

  /// Describes an unresolved pair with `classifier`'s catalog and shapes.
  static func describe(_ pair: KeyValue, classifier: inout KeyspaceClassifier) -> KeyspaceUnresolvedKey {
    var described = KeyspaceUnresolvedKey(
      key: pair.key, components: "unparsable", specificationName: nil, legacyName: nil, fields: [], fits: [])
    let components: [RawKeyComponent]
    do {
      components = try KeyspaceKeyBytes.components(of: pair.key)
    } catch {
      described.components = "unparsable: \(error)"
      return described
    }
    described.components = "(" + components.map(Self.describe).joined(separator: ", ") + ")"
    if components.count >= 2, case .text(let space) = components[0], case .number(let id) = components[1] {
      let names = space == "i" ? classifier.catalog.indexes : space == "t" ? classifier.catalog.tables : [:]
      described.specificationName = id.specInteger.flatMap { names[$0] }
      described.legacyName = id.legacyInteger.flatMap { names[$0] }
    }
    if pair.key.count > 1, pair.key[1] == UInt8(ascii: "t") {
      do {
        if case .document(let document) = try ValueCodec.decode(.init(pair.value)) { described.fields = document.map(\.name) }
      } catch {
        described.fields = ["(value does not decode: \(error))"]
      }
      described.fits = classifier.tablesFitting(pair.value)
    }
    return described
  }

  private static func describe(_ component: RawKeyComponent) -> String {
    switch component {
    case .null: "null"
    case .falseValue: "false"
    case .trueValue: "true"
    case .zero: "0"
    case .blob: "blob"
    case .text(let text): "\"\(text)\""
    case .number(let number):
      "number(spec \(number.specInteger.map(String.init) ?? "non-integer"), legacy \(number.legacyInteger.map(String.init) ?? "non-integer"))"
    }
  }
}
