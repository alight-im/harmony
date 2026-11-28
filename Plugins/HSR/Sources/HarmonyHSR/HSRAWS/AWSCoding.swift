// Part of the `HSRAWS` script module: in a Work script its folder is one
// module, the runtime every generated AWS service module (`HSRAWSEC2`, …)
// builds on (PLUGIN_ARCHITECTURE.md, Tool discovery).
#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// AWS timestamps as the CLI writes them (ISO 8601: `2026-11-20T10:15:31+00:00`,
/// with or without fractional seconds or `Z`) and reads them back, without
/// a calendar: civil dates to days by Howard Hinnant's algorithm.
enum AWSTimestamp {
  /// The date of an ISO 8601 timestamp, nil when it is not one.
  static func date(_ text: String) -> Date? {
    let characters = Array(text.utf8)
    func number(_ from: Int, _ count: Int) -> Int? {
      guard from + count <= characters.count else { return nil }
      var value = 0
      for byte in characters[from..<(from + count)] {
        guard byte >= 48, byte <= 57 else { return nil }
        value = value * 10 + Int(byte - 48)
      }
      return value
    }
    guard let year = number(0, 4), let month = number(5, 2), let day = number(8, 2), characters.count >= 19,
      let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2)
    else { return nil }
    var index = 19
    var fraction = 0.0
    if index < characters.count, characters[index] == UInt8(ascii: ".") {
      index += 1
      var scale = 0.1
      while index < characters.count, characters[index] >= 48, characters[index] <= 57 {
        fraction += Double(characters[index] - 48) * scale
        scale /= 10
        index += 1
      }
    }
    var offset = 0
    if index < characters.count, characters[index] == UInt8(ascii: "+") || characters[index] == UInt8(ascii: "-") {
      let sign = characters[index] == UInt8(ascii: "-") ? -1 : 1
      guard let hours = number(index + 1, 2) else { return nil }
      let minutesStart = index + 3 < characters.count && characters[index + 3] == UInt8(ascii: ":") ? index + 4 : index + 3
      offset = sign * (hours * 3600 + (number(minutesStart, 2) ?? 0) * 60)
    }
    let seconds = days(year: year, month: month, day: day) * 86_400 + hour * 3600 + minute * 60 + second - offset
    return Date(timeIntervalSince1970: Double(seconds) + fraction)
  }

  /// `date` as ISO 8601 in UTC: `2026-11-20T10:15:31Z`.
  static func text(_ date: Date) -> String {
    let total = Int(date.timeIntervalSince1970.rounded(.down))
    let days = total >= 0 ? total / 86_400 : (total - 86_399) / 86_400
    let remainder = total - days * 86_400
    let (year, month, day) = civil(days)
    func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
    return "\(year)-\(two(month))-\(two(day))T\(two(remainder / 3600)):\(two(remainder % 3600 / 60)):\(two(remainder % 60))Z"
  }

  /// Days from 1970-01-01 to a civil date.
  static func days(year: Int, month: Int, day: Int) -> Int {
    let y = month <= 2 ? year - 1 : year
    let era = (y >= 0 ? y : y - 399) / 400
    let yearOfEra = y - era * 400
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    return era * 146_097 + dayOfEra - 719_468
  }

  /// The civil date `days` after 1970-01-01.
  static func civil(_ days: Int) -> (year: Int, month: Int, day: Int) {
    let z = days + 719_468
    let era = (z >= 0 ? z : z - 146_096) / 146_097
    let dayOfEra = z - era * 146_097
    let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let monthIndex = (5 * dayOfYear + 2) / 153
    let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
    let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
    return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
  }
}

/// The JSON the CLI reads and writes: `--cli-input-json` in, `--output json` out.
enum AWSCoding {
  static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(AWSTimestamp.text(date))
    }
    return encoder
  }

  static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      do {
        let text = try container.decode(String.self)
        guard let date = AWSTimestamp.date(text) else {
          throw DecodingError.dataCorruptedError(in: container, debugDescription: "\(text) is not an ISO 8601 timestamp")
        }
        return date
      } catch DecodingError.typeMismatch {
        // Some services answer seconds since 1970 rather than text.
        return Date(timeIntervalSince1970: try container.decode(Double.self))
      }
    }
    return decoder
  }

  /// `input` as the JSON `--cli-input-json` reads.
  static func json<Input: Encodable>(_ input: Input, service: String, operation: String) throws -> String {
    do {
      return String(decoding: try encoder.encode(input), as: UTF8.self)
    } catch {
      throw AWSError(kind: .invalidInput, service: service, operation: operation, message: "The input could not be encoded: \(error)")
    }
  }

  /// The CLI's answer `text` as `type`; an empty answer reads as `{}`.
  static func decode<Output: Decodable>(_ type: Output.Type, from text: String, service: String, operation: String) throws -> Output {
    // FoundationEssentials, which script modules get, has no `trimmingCharacters`.
    let trimmed = String(text.drop(while: \.isWhitespace).reversed().drop(while: \.isWhitespace).reversed())
    do {
      return try decoder.decode(type, from: Data((trimmed.isEmpty ? "{}" : trimmed).utf8))
    } catch {
      throw AWSError(
        kind: .unexpectedOutput, service: service, operation: operation,
        message: "The answer is not a \(Output.self): \(error). It began: \(trimmed.prefix(300))")
    }
  }
}
