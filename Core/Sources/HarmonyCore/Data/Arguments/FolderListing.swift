import Foundation
import Kten

/// Listing the folders on one of the person's computers, for the app's
/// folder browser (docs/DATA.md, Choosing a folder).
///
/// It travels as a forwarded call's request (`host_call`), so the server
/// passes it on unread. Its marker is no start of an HSR request: a script's
/// request is always encoded by its host, so no script can ask for a listing,
/// and a tunnel which does not know it answers with an HSR error.
public enum FolderListing {
  /// The most folders one answer names.
  public static let cap = 500
  /// How long the call may take, in seconds.
  public static let seconds: Int64 = 10

  private static let marker = Data("harmony.folders.1\n".utf8)

  public struct Request: Codable, Sendable, Equatable {
    /// The folder to list, a full path the computer answered; nil is the
    /// home folder.
    public var path: String?
    /// Inspect only the path and its accessibility without listing its children.
    public var checkOnly: Bool?
    public init(path: String?, checkOnly: Bool? = nil) {
      self.path = path
      self.checkOnly = checkOnly
    }
  }

  public struct Folder: Codable, Sendable, Equatable, Identifiable {
    public var name: String
    /// The full path on the computer, what listing or choosing it takes.
    public var path: String
    /// Whether it is a Git or Cairn folder.
    public var isRepository: Bool
    public var id: String { path }

    public init(name: String, path: String, isRepository: Bool) {
      self.name = name
      self.path = path
      self.isRepository = isRepository
    }
  }

  /// Why a folder could not be listed.
  public enum Problem: String, Codable, Sendable {
    case gone, denied, notFolder
    /// The call was not the person's own.
    case refused
    case failed
  }

  public struct Answer: Codable, Sendable, Equatable {
    /// The folder listed, links and `..` resolved.
    public var path: String
    public var name: String
    /// The folder above, nil at the top.
    public var parent: String?
    /// Sorted as the computer sorts file names, hidden ones left out.
    public var folders: [Folder]
    /// Whether there are folders beyond those named.
    public var more: Bool
    public var problem: Problem?

    public init(
      path: String, name: String, parent: String?, folders: [Folder] = [], more: Bool = false, problem: Problem? = nil
    ) {
      self.path = path
      self.name = name
      self.parent = parent
      self.folders = folders
      self.more = more
      self.problem = problem
    }
  }

  /// Whether `bytes` are a listing request or answer.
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
