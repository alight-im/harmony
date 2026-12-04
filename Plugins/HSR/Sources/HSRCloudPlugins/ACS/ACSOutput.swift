import ACSResponses
#if os(WASI)
  import FoundationEssentials
#else
  import Foundation
#endif

enum ACSOutput {
  static func decode<Value: Decodable>(_ type: Value.Type, from text: String, command: String) throws -> Value {
    do {
      return try JSONDecoder().decode(type, from: Data(text.utf8))
    } catch {
      throw CloudCommandError.unexpectedOutput(
        tool: "ACS", command: command, reason: ACSProblem.undecodable("\(Value.self)", error, status: 200).reason)
    }
  }

  static func lines(_ text: String) -> [String] {
    let trimmed = text.hasSuffix("\n") ? String(text.dropLast()) : text
    return trimmed.isEmpty ? [] : trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }
}

/// A control-plane list: `{"items": [...], "total": …, "nextOffset": …}`.
struct ACSList<Item: Decodable>: Decodable {
  var items: [Item]
}
