import KwiftDB

extension Caller {
  /// The account the caller acts for: the text identity `authenticate` gave.
  ///
  /// - Throws: `FunctionFailure.refused` before the first `welcome`, when the
  ///   identity is still `Null`.
  public var owner: String {
    get throws {
      guard case .text(let owner) = identity, !owner.isEmpty else {
        throw FunctionFailure.refused("sign in required")
      }
      return owner
    }
  }
}

/// Checks applied to function arguments.
enum Check {
  /// The largest message text accepted, in characters.
  static let maximumText = 500_000

  /// Decodes a function's arguments, refusing malformed ones.
  ///
  /// No arguments (`null`, what a client sends for a function that took none)
  /// reads as an empty document, so a function that later gains optional
  /// fields still answers the clients that send none.
  static func arguments<T: Decodable>(_ type: T.Type, from value: Value) throws -> T {
    do {
      if case .null = value { return try ValueDecoder().decode(type, from: .document(try Document())) }
      return try ValueDecoder().decode(type, from: value)
    } catch {
      throw FunctionFailure.refused("invalid arguments")
    }
  }

  /// Refuses an id that is empty or longer than 128 characters.
  static func id(_ id: String, _ what: String) throws {
    guard !id.isEmpty, id.count <= 128 else { throw FunctionFailure.refused("invalid \(what) id") }
  }

  /// Encodes a function's answer.
  static func answer<T: Encodable>(_ value: T) throws -> Value {
    try ValueEncoder().encode(value)
  }
}

extension HarmonyRows {
  /// The project a row should name: nil for nil or empty, else `project`
  /// once it is checked to be one of `owner`'s projects.
  ///
  /// - Throws: `FunctionFailure.refused` when there is no such project.
  func project(_ project: String?, owner: String) async throws -> String? {
    guard let project, !project.isEmpty else { return nil }
    guard try await find(ProjectRecord.Key(owner: owner, project: project)) != nil else {
      throw FunctionFailure.refused("no such project")
    }
    return project
  }
}
