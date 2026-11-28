import KwiftDB

/// Migration 6: every conversation gets its own computer and folder, and a
/// chat's switch to Work its record (docs/DATA.md, Where a conversation
/// works, and Database migrations).
///
/// `conversations` is remade with the current schema, which adds the
/// optional `device` and `upgrade` columns, and every row is carried across
/// with only these changes:
///
/// - A row with a `folder` gets the `device` of the owner's first Work folder
///   (in key order) with that `path` and a device: the computer its tunnel
///   tools already ran on. With none, it stays on Cloud.
/// - A `chat` with no `folder` gets the `folder` and `device` of the owner's
///   most recently updated Work conversation that has a folder: where the
///   person last worked. With none, it stays on Cloud with no folder.
///
/// A database without `conversations`, or whose table already has the
/// current schema, is left as it is.
struct ConversationWorkPlacesMigration: DatabaseMigration {
  let id = 6
  let name = "conversation-work-places"

  func apply(to database: Database, log: @Sendable (String) -> Void) async throws -> String {
    let catalog = await database.tables()
    let current = try HarmonyTable.conversations.schema
    guard let existing = try await catalog.table(named: current.name) else { return "no conversations table" }
    guard existing.schema != current else { return "conversations already current" }
    let added = Set(current.columns.map(\.name)).subtracting(existing.schema.columns.map(\.name))
    guard current.columns.filter({ added.contains($0.name) }).allSatisfy(\.optional),
      Set(existing.schema.columns.map(\.name)).isSubset(of: current.columns.map(\.name))
    else {
      throw KwiftDBError.invalidSchema("\(name): conversations changes more than optional columns")
    }
    let folders = try await Self.computers(catalog)
    let rows = try await catalog.query(Query(table: existing))
    let lastPlaces = Self.lastWorkPlaces(rows, computers: folders)
    try await catalog.drop(existing)
    let replacement = try await catalog.create(current)
    var placed = 0
    var chats = 0
    for row in rows {
      var fields = row.fields.filter { $0.name != "device" }
      if case .text(let owner)? = row["owner"] {
        if case .text(let path)? = row["folder"] {
          if let device = folders[FolderKey(owner: owner, path: path)] {
            fields.append(DocumentField("device", .text(device)))
            placed += 1
          }
        } else if row["kind"] == .text(ConversationKind.chat.rawValue), let place = lastPlaces[owner] {
          fields = fields.filter { $0.name != "folder" }
          fields.append(DocumentField("folder", .text(place.path)))
          if let device = place.device { fields.append(DocumentField("device", .text(device))) }
          chats += 1
        }
      }
      try await catalog.insert(try Document(fields), into: replacement)
    }
    log("\(name): carried \(rows.count) conversations rows across")
    return "remade \(rows.count) conversations rows: \(placed) given their folder's computer, "
      + "\(chats) chats given the last Work place"
  }

  /// `conversations` has the current schema.
  func verify(_ database: Database) async throws {
    let catalog = await database.tables()
    guard let existing = try await catalog.table(named: HarmonyTable.conversations.name) else { return }
    guard existing.schema == (try HarmonyTable.conversations.schema) else {
      throw KwiftDBError.invalidSchema("conversations does not have the current schema after \(name)")
    }
  }

  /// One owner's Work folder path.
  private struct FolderKey: Hashable {
    var owner: String
    var path: String
  }

  /// Where a conversation works: a folder path, and its computer (nil for
  /// Cloud).
  private struct Place {
    var path: String
    var device: String?
    var updated: Number
  }

  /// The computer of each owner's Work folder path: the first row in key
  /// order with that path and a device.
  private static func computers(_ catalog: TableCatalog) async throws -> [FolderKey: String] {
    guard let table = try await catalog.table(named: HarmonyTable.workFolders.name) else { return [:] }
    var computers: [FolderKey: String] = [:]
    for row in try await catalog.query(Query(table: table)) {
      guard case .text(let owner)? = row["owner"], case .text(let path)? = row["path"],
        case .text(let device)? = row["device"]
      else { continue }
      let key = FolderKey(owner: owner, path: path)
      if computers[key] == nil { computers[key] = device }
    }
    return computers
  }

  /// Each owner's most recently updated Work conversation with a folder, as
  /// a place.
  private static func lastWorkPlaces(_ rows: [Document], computers: [FolderKey: String]) -> [String: Place] {
    var places: [String: Place] = [:]
    for row in rows where row["kind"] == .text(ConversationKind.work.rawValue) {
      guard case .text(let owner)? = row["owner"], case .text(let path)? = row["folder"],
        case .number(let updated)? = row["updated"]
      else { continue }
      if let known = places[owner], known.updated >= updated { continue }
      places[owner] = Place(path: path, device: computers[FolderKey(owner: owner, path: path)], updated: updated)
    }
    return places
  }
}
