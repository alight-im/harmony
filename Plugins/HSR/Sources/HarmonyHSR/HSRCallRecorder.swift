// HSR script SDK: part of the HarmonyHSR module every Work script imports.
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif
import Kten
import Synchronization

/// A call written down instead of made, for a button to make when it is
/// pressed (``Show/action(_:destructive:_:)``).
public struct HSRRecordedCall: Codable, Sendable, Equatable {
  /// The machine it runs on; nil for the one the script ran on.
  public var machine: String?
  /// The host request, without its machine.
  public var request: Data

  /// The App and the operation the request really names, for the person to
  /// read: a button's own name is only what the script says it does.
  public func target() throws -> (app: String, operation: String) {
    let host = try HSRWire.decode(HSRHostRequest.self, from: request)
    var operation = host.operation
    if host.plugin == "aws", host.operation == "call" {
      let call = try HSRWire.decode(CommandLineCall.self, from: host.payload)
      operation = "\(call.service) \(call.operation)"
    }
    return (Self.shown(host.plugin), Self.shown(operation))
  }

  /// The most characters of one value a person is asked to read.
  static let longestValue = 120
  /// The most lines of a call's inputs; a last line says how many more there are.
  static let mostLines = 20

  /// One line of ``inputs()``.
  private struct Line {
    var name: String
    var value: String
    /// Whether it is an option of the call, not part of what it is given.
    var isOption = false
    var text: String { "\(name): \(value)" }
  }

  /// What the call is given, one `name: value` a line, such as the file it
  /// writes: read from the request, so it is what the App will get. Each value
  /// is cut at ``longestValue`` characters and says so. Past ``mostLines``
  /// lines the options and the first line of each name stay.
  ///
  /// Names and values are escaped (``shown(_:isName:)``), and a name never
  /// holds a space, so no input can pass for another line, for the App the
  /// call is made for, or for one of AWS's options, whose names do.
  public func inputs() throws -> String? {
    let host = try HSRWire.decode(HSRHostRequest.self, from: request)
    var header: [String] = []
    if let app = host.appID { header.append("For the App: \(Self.shown(app))") }
    if host.component == .helper { header.append("App component: helper") }
    var payload = try KtenBinaryCodec.decode(host.payload)
    var lines: [Line] = []
    var options: [Line] = []
    if host.plugin == "aws", case .object(var members) = payload {
      // A generated operation (`ec2 stop-instances`) carries AWS's input
      // members beside its options, which are all under `hsr.`.
      let isGenerated = host.operation.contains(" ")
      var settings: [String: KtenValue] = [:]
      for (name, value) in members where name.hasPrefix("hsr.") {
        members[name] = nil
        settings[String(name.dropFirst(4))] = value
      }
      if !isGenerated {
        for name in ["region", "profile"] {
          if let value = members.removeValue(forKey: name) { settings[name] = value }
        }
        members["confirmed"] = nil
      }
      // The press itself is the person's agreement.
      settings["confirmed"] = nil
      // ``target()`` names these.
      if host.operation == "call" { for name in ["service", "operation"] { members[name] = nil } }
      // AWS takes its input as JSON; a person reads its members.
      if host.operation == "call", case .string(let input)? = members["input"] {
        let value = try ServiceInput.value(of: input)
        if case .object(let values) = value {
          members["input"] = nil
          for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            Self.write(value, as: Self.shown(name, isName: true), to: &lines)
          }
        } else {
          members["input"] = value
        }
      }
      for (name, value) in settings.sorted(by: { $0.key < $1.key }) where value != .null {
        Self.write(value, as: "AWS \(Self.shown(name, isName: true))", to: &options)
      }
      payload = .object(members)
    }
    switch payload {
    case .object(let members):
      // A nil option of the call itself is not given.
      for (name, value) in members.sorted(by: { $0.key < $1.key }) where value != .null {
        Self.write(value, as: Self.shown(name, isName: true), to: &lines)
      }
    case .null: break
    default: Self.write(payload, as: "value", to: &lines)
    }
    lines += options.map { Line(name: $0.name, value: $0.value, isOption: true) }
    let text = (header + Self.limited(lines)).joined(separator: "\n")
    return text.isEmpty ? nil : text
  }

  private static func limited(_ lines: [Line]) -> [String] {
    guard lines.count > mostLines else { return lines.map(\.text) }
    var names: Set<String> = []
    var first: [Int] = []
    var later: [Int] = []
    for (index, line) in lines.enumerated() {
      if line.isOption { continue }
      if names.insert(line.name).inserted { first.append(index) } else { later.append(index) }
    }
    let options = lines.indices.filter { lines[$0].isOption }
    let kept = (options + first + later).prefix(mostLines).sorted()
    return kept.map { lines[$0].text } + ["and \(lines.count - kept.count) more"]
  }

  private static func write(_ value: KtenValue, as name: String, to lines: inout [Line]) {
    func line(_ text: String) { lines.append(Line(name: name, value: text)) }
    switch value {
    case .null: line("none")
    case .bool(let flag): line(flag ? "yes" : "no")
    case .signed(let number): line("\(number)")
    case .unsigned(let number): line("\(number)")
    case .floating(let number): line("\(number)")
    case .string(let text):
      let cut = text.unicodeScalars.count > longestValue
      line(shown(String(String.UnicodeScalarView(text.unicodeScalars.prefix(longestValue)))) + (cut ? "… (cut)" : ""))
    case .bytes(let bytes): line("\(bytes.count) bytes")
    case .array(let values):
      if values.isEmpty { line("empty") }
      for value in values { write(value, as: name, to: &lines) }
    case .object(let members):
      if members.isEmpty { line("empty") }
      for (member, value) in members.sorted(by: { $0.key < $1.key }) {
        write(value, as: "\(name).\(shown(member, isName: true))", to: &lines)
      }
    }
  }

  /// `text` as one line that hides nothing: line breaks, control, invisible
  /// and bidirectional characters, unusual spaces and every space of a run
  /// but its first are written as escapes. A name (`isName`) has no plain
  /// space or colon either.
  public static func shown(_ text: String, isName: Bool = false) -> String {
    var result = ""
    var afterSpace = false
    for scalar in text.unicodeScalars {
      let isSpace = scalar == " "
      let escaped: Bool
      switch scalar {
      case "\n": result += "\\n"
      case "\r": result += "\\r"
      case "\t": result += "\\t"
      case "\\": result += "\\\\"
      default:
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned:
          escaped = true
        case .spaceSeparator: escaped = !isSpace || isName || afterSpace
        default: escaped = isName && scalar == ":"
        }
        if escaped {
          result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
        } else {
          result.unicodeScalars.append(scalar)
        }
      }
      afterSpace = isSpace
    }
    return result
  }
}

/// A JSON input's values, as the ones the rest of a call is written in.
private struct ServiceInput: Decodable {
  var value: KtenValue

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      value = .null
    } else if let members = try Self.read([String: ServiceInput].self, in: container) {
      value = .object(members.mapValues(\.value))
    } else if let values = try Self.read([ServiceInput].self, in: container) {
      value = .array(values.map(\.value))
    } else if let flag = try Self.read(Bool.self, in: container) {
      value = .bool(flag)
    } else if let number = try Self.read(Int64.self, in: container) {
      value = .signed(number)
    } else if let number = try Self.read(Double.self, in: container) {
      value = .floating(number)
    } else {
      value = .string(try container.decode(String.self))
    }
  }

  /// `text`'s values; the text itself when it is not JSON, which AWS will
  /// refuse and the person sees as it is.
  static func value(of text: String) throws -> KtenValue {
    do {
      return try JSONDecoder().decode(ServiceInput.self, from: Data(text.utf8)).value
    } catch is DecodingError {
      return .string(text)
    }
  }

  /// Whether a person can be shown all of `input`: a JSON value which names
  /// no member twice, since readers differ on which of the two they take, or
  /// else text short enough to show whole.
  static func showsWhole(_ input: String) throws -> Bool {
    let data = Data(input.utf8)
    do { _ = try JSONDecoder().decode(ServiceInput.self, from: data) } catch is DecodingError {
      return input.unicodeScalars.count <= HSRRecordedCall.longestValue
    }
    return try !namesAMemberTwice(data)
  }

  /// Whether an object of the valid JSON `json` names a member twice.
  private static func namesAMemberTwice(_ json: Data) throws -> Bool {
    let bytes = [UInt8](json)
    var objects: [Set<String>] = []
    var start: Int?
    var last: ClosedRange<Int>?
    var escaped = false
    for (index, byte) in bytes.enumerated() {
      if let opened = start {
        if escaped {
          escaped = false
        } else if byte == UInt8(ascii: "\\") {
          escaped = true
        } else if byte == UInt8(ascii: "\"") {
          last = opened...index
          start = nil
        }
        continue
      }
      switch byte {
      case UInt8(ascii: "\""): start = index
      case UInt8(ascii: "{"): objects.append([])
      case UInt8(ascii: "}"): _ = objects.popLast()
      case UInt8(ascii: ":"):
        // Outside a string, a colon follows a member's name.
        guard let last, !objects.isEmpty, case .string(let name) = try value(of: String(decoding: bytes[last], as: UTF8.self))
        else { return true }
        if !objects[objects.count - 1].insert(name).inserted { return true }
      default: break
      }
    }
    return false
  }

  /// The value when it is a `type`; nil when it is of another.
  private static func read<Value: Decodable>(_ type: Value.Type, in container: any SingleValueDecodingContainer) throws -> Value? {
    do { return try container.decode(type) } catch is DecodingError { return nil }
  }
}

/// What any call of the AWS App's names, whichever function made it.
private struct CommandLineCall: Decodable {
  var service: String
  var operation: String
  var input: String?
}

/// Runs a button's closure with every HSR call written down instead of made,
/// files included. A script runs on one thread.
enum HSRCallRecorder {
  /// A button may keep just one request. A closure which catches the first
  /// call's error and keeps calling cannot grow an array of requests.
  private final class Recording: Sendable {
    private final class Entry: Sendable {
      let call: HSRRecordedCall
      init(_ call: HSRRecordedCall) { self.call = call }
    }

    private let first = AtomicLazyReference<Entry>()
    private let repeated = Atomic<Bool>(false)

    var call: HSRRecordedCall? { first.load()?.call }
    var hasSeveralCalls: Bool { repeated.load(ordering: .acquiring) }

    func record(_ call: HSRRecordedCall) {
      let entry = Entry(call)
      if first.storeIfNil(entry) !== entry {
        repeated.store(true, ordering: .releasing)
      }
    }
  }

  /// Set while a button's closure runs, for that closure only.
  @TaskLocal private static var recording: Recording?

  static var isRecording: Bool { recording != nil }

  /// The largest request a button may hold.
  static let mostBytes = 4 * 1024

  /// The one call `body` makes.
  ///
  /// - Throws: ``HSRButtonError``, or what `body` threw before its call.
  static func call(of body: () throws -> Any) throws -> HSRRecordedCall {
    let recording = Recording()
    do {
      _ = try $recording.withValue(recording) { try body() }
    } catch {
      // The call ends the closure by throwing, as whatever its caller made of it.
      if recording.call == nil { throw error }
    }
    guard let call = recording.call else { throw HSRButtonError.noCall }
    guard !recording.hasSeveralCalls else { throw HSRButtonError.severalCalls }
    guard call.request.count <= mostBytes else { throw HSRButtonError.tooLarge }
    let host = try HSRWire.decode(HSRHostRequest.self, from: call.request)
    if host.plugin == "HSR", host.operation == "bots.perform" { throw HSRButtonError.messagesBot }
    if host.plugin == "aws", host.operation == "call",
      let input = try HSRWire.decode(CommandLineCall.self, from: host.payload).input, try !ServiceInput.showsWhole(input)
    {
      throw HSRButtonError.unreadableInput
    }
    return call
  }

  /// Writes `request` down and answers the error that ends the closure.
  static func note(_ request: Data) throws -> any Error {
    var host = try HSRWire.decode(HSRHostRequest.self, from: request)
    let machine = host.on
    host.on = nil
    recording?.record(HSRRecordedCall(machine: machine, request: try HSRWire.encode(host)))
    return Written()
  }

  private struct Written: Error {}
}

/// Why a button was left out of a list.
enum HSRButtonError: Error, LocalizedError {
  case noCall
  case severalCalls
  case tooLarge
  case messagesBot
  case unreadableInput

  var errorDescription: String? {
    switch self {
    case .noCall: "its closure calls no HSR function"
    case .severalCalls: "its closure makes more than one call; a button makes one"
    case .tooLarge: "its call is too large"
    case .messagesBot: "a button cannot message a Bot"
    case .unreadableInput: "its input cannot be shown whole; give JSON which names each member once"
    }
  }
}
