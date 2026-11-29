import Foundation

#if canImport(FoundationXML)
  import FoundationXML
#endif

/// One value of a `.klist` document, our typed settings format
/// (languages/klf-kira/languages/kira/docs/klist.md): a dict, an array, a
/// string, a number (an exact decimal, kept as written), a boolean, a date
/// (`YYYY-MM-DDTHH:MM:SSZ`) or data.
public indirect enum KListValue: Sendable, Equatable {
  case dict([String: KListValue])
  case array([KListValue])
  case string(String)
  case number(String)
  case bool(Bool)
  case date(String)
  case data(Data)

  /// The value a `.klist` document holds.
  ///
  /// - Throws: ``KListError`` naming what is wrong.
  public init(document: Data) throws {
    let reader = KListReader()
    let parser = XMLParser(data: document)
    parser.delegate = reader
    parser.shouldProcessNamespaces = false
    guard parser.parse() else {
      throw reader.failure ?? KListError.malformed(parser.parserError.map { "\($0)" } ?? "the XML could not be read")
    }
    if let failure = reader.failure { throw failure }
    guard let root = reader.root else { throw KListError.malformed("<klist version=\"1\"> holds no value") }
    self = root
  }
}

/// Why a `.klist` could not be read.
public enum KListError: Error, Equatable, Sendable, CustomStringConvertible {
  case malformed(String)
  case missing(String)
  case mismatch(String, String)

  public var description: String {
    switch self {
    case .malformed(let reason): "The klist is malformed: \(reason)."
    case .missing(let path): "The klist has no \(path)."
    case .mismatch(let path, let expected): "The klist's \(path) is not \(expected)."
    }
  }
}

/// Builds a ``KListValue`` from XML parser events.
final class KListReader: NSObject, XMLParserDelegate {
  /// A container being filled: its values, and the key it goes under.
  private struct Open {
    var element: String
    var key: String?
    var dict: [String: KListValue] = [:]
    var array: [KListValue] = []
  }

  private var stack: [Open] = []
  private var text = ""
  private var leafKey: String?
  private var sawKlist = false
  private(set) var root: KListValue?
  private(set) var failure: KListError?

  private func fail(_ reason: String, _ parser: XMLParser) {
    if failure == nil { failure = .malformed(reason) }
    parser.abortParsing()
  }

  func parser(
    _ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
    attributes: [String: String] = [:]
  ) {
    let key = attributes["key"]
    if element == "klist" {
      guard !sawKlist, attributes["version"] == "1" else { return fail("the root must be one <klist version=\"1\">", parser) }
      sawKlist = true
      return
    }
    guard sawKlist else { return fail("<\(element)> is outside <klist>", parser) }
    let inDict = stack.last?.element == "dict"
    guard inDict == (key != nil) else {
      return fail(inDict ? "<\(element)> in a dict needs a key" : "<\(element)> outside a dict has a key", parser)
    }
    switch element {
    case "dict", "array": stack.append(Open(element: element, key: key))
    case "string", "number", "true", "false", "date", "data":
      leafKey = key
      text = ""
    default: fail("<\(element)> is not a klist element", parser)
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

  func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
    let value: KListValue
    let key: String?
    switch element {
    case "klist": return
    case "dict", "array":
      guard let open = stack.popLast() else { return fail("</\(element)> closes nothing", parser) }
      value = element == "dict" ? .dict(open.dict) : .array(open.array)
      key = open.key
    case "string":
      value = .string(text)
      key = leafKey
    case "number":
      let number = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !number.isEmpty else { return fail("a number is empty", parser) }
      value = .number(number)
      key = leafKey
    case "true", "false":
      value = .bool(element == "true")
      key = leafKey
    case "date":
      value = .date(text.trimmingCharacters(in: .whitespacesAndNewlines))
      key = leafKey
    case "data":
      guard let bytes = Data(base64Encoded: text.filter { !$0.isWhitespace }) else { return fail("data is not base64", parser) }
      value = .data(bytes)
      key = leafKey
    default: return
    }
    text = ""
    guard !stack.isEmpty else {
      guard root == nil else { return fail("<klist> holds more than one value", parser) }
      root = value
      return
    }
    if let key {
      guard stack[stack.count - 1].dict[key] == nil else { return fail("the key \(key) appears twice", parser) }
      stack[stack.count - 1].dict[key] = value
    } else {
      stack[stack.count - 1].array.append(value)
    }
  }

  func parser(_ parser: XMLParser, parseErrorOccurred error: any Error) {
    if failure == nil { failure = .malformed("\(error)") }
  }
}
