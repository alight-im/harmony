import Foundation
import Kten

/// What a Work folder tells the agent working in it: its `AGENTS.md` and the
/// names and descriptions of its skills, read by the computer doing the work
/// (docs/DATA.md, Folder instructions).
///
/// Like ``FolderListing`` it travels as a forwarded call's request
/// (`host_call`) with a marker no HSR request starts with. Only the server's
/// reply run queues it: a script's, an App's or an app's request with the
/// marker is refused, and a tunnel which does not know it answers with an HSR
/// error.
public enum FolderInstructions {
  /// The most bytes of `AGENTS.md` read.
  public static let instructionsLimit = 64 * 1024
  /// The most skills one answer names.
  public static let skillLimit = 200
  /// The most bytes read from the start of each `SKILL.md`.
  public static let skillReadLimit = 4 * 1024
  /// The most characters of a skill's name.
  public static let nameLimit = 100
  /// The most characters of a skill's description.
  public static let descriptionLimit = 500
  /// How long the computer may spend reading, in seconds.
  public static let readSeconds: Int64 = 5
  /// How long the call may take, in seconds.
  public static let callSeconds: Int64 = 10

  private static let marker = Data("harmony.instructions.1\n".utf8)

  /// The folder is the call's own, so there is nothing to ask for.
  public struct Request: Codable, Sendable, Equatable {
    public init() {}
  }

  public struct Skill: Codable, Sendable, Equatable {
    public var name: String
    public var description: String
    /// Where its `SKILL.md` is, relative to the folder.
    public var path: String
    public init(name: String, description: String, path: String) {
      self.name = name
      self.description = description
      self.path = path
    }
  }

  public struct Contents: Codable, Sendable, Equatable {
    /// The text of `AGENTS.md`; nil when the folder has none.
    public var instructions: String?
    /// Whether `instructions` is only the start of the file.
    public var instructionsCut: Bool
    public var skills: [Skill]
    /// Whether there are skills beyond those named.
    public var moreSkills: Bool

    public init(
      instructions: String? = nil, instructionsCut: Bool = false, skills: [Skill] = [], moreSkills: Bool = false
    ) {
      self.instructions = instructions
      self.instructionsCut = instructionsCut
      self.skills = skills
      self.moreSkills = moreSkills
    }

    /// Whether the folder has nothing to tell.
    public var isEmpty: Bool { instructions == nil && skills.isEmpty }
  }

  /// Why the folder could not be read; the server asks again.
  public enum Problem: String, Codable, Sendable {
    /// The call was not a reply's.
    case refused
    /// The call has no folder, or it is gone.
    case noFolder
    /// The folder did not answer within ``readSeconds``.
    case timedOut
    /// A file or folder could not be read.
    case unreadable
  }

  public struct Answer: Codable, Sendable, Equatable {
    public var contents: Contents
    /// What was left out of `contents`, and why, such as a skill without a name.
    public var skipped: [String]
    public var problem: Problem?

    public init(contents: Contents = Contents(), skipped: [String] = [], problem: Problem? = nil) {
      self.contents = contents
      self.skipped = skipped
      self.problem = problem
    }
  }

  /// What the person's apps are told was loaded.
  public struct Loaded: Codable, Sendable, Equatable {
    /// Whether an `AGENTS.md` was loaded.
    public var hasInstructions: Bool
    /// The names of the skills loaded.
    public var skills: [String]
    public init(hasInstructions: Bool, skills: [String]) {
      self.hasInstructions = hasInstructions
      self.skills = skills
    }
  }

  /// Whether `bytes` are a request or an answer.
  public static func matches(_ bytes: Data) -> Bool { bytes.starts(with: marker) }

  public static func encode<Value: Encodable>(_ value: Value) throws -> Data {
    marker + (try KtenEncoder().encode(value))
  }

  /// - Throws: ``Unreadable`` for bytes without the marker, or Kten's error.
  public static func decode<Value: Decodable>(_ type: Value.Type, from bytes: Data) throws -> Value {
    guard matches(bytes) else { throw Unreadable() }
    return try KtenDecoder().decode(type, from: Data(bytes.dropFirst(marker.count)))
  }

  public struct Unreadable: Error {}
}
