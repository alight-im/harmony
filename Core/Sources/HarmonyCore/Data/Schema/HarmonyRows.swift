import Foundation
import KwiftDB

/// Typed row access for Harmony's functions and server code.
///
/// Wraps one `RecordedRun`, so every read is recorded for sync and every write
/// joins the run's batch. Rows go in and out as `HarmonyRecord` values through
/// `ValueEncoder`/`ValueDecoder`.
public struct HarmonyRows: Sendable {
  private let run: RecordedRun

  public init(_ run: RecordedRun) { self.run = run }

  /// The row with this primary key, or nil.
  public func find<Key: HarmonyKey>(_ key: Key) async throws -> Key.Record? {
    let table = try await self.table(Key.Record.table)
    let conditions = zip(table.schema.primaryKey, key.values).map { Condition.equals($0, $1) }
    return try await all(Key.Record.self, where: conditions, limit: 1).first
  }

  /// The rows matching every condition, in `orders` then primary-key order.
  public func all<Record: HarmonyRecord>(
    _ type: Record.Type = Record.self,
    where conditions: [Condition] = [],
    orderedBy orders: [Order] = [],
    limit: Int? = nil
  ) async throws -> [Record] {
    let table = try await self.table(Record.table)
    let query = Query(table: table, conditions: conditions, orders: orders, limit: limit)
    return try await run.tables().query(query).map { try $0.decode(Record.self) }
  }

  /// Inserts the row, or replaces the row with the same primary key.
  public func save<Record: HarmonyRecord>(_ record: Record) async throws {
    if let message = record as? MessageRecord { return try await save(message) }
    try await save(row: record)
  }

  /// Writes the row alone, without what its type keeps in step with it.
  func save<Record: HarmonyRecord>(row record: Record) async throws {
    try await run.tables().replace(try Document(encoding: record), in: try await table(Record.table))
  }

  /// Saves a conversation and its ordered navigation entry atomically. A
  /// conversation that is not listed (temporary, or a sub-agent) has no
  /// entry, so it stays out of history.
  public func save(_ record: ConversationRecord) async throws {
    let prior = try await find(record.key)
    if let bot = record.botID, bot != BotRecord.chatID {
      let timer = try await find(TimerRecord.Key(owner: record.owner, timer: record.conversation))
      try await updateTimeline(for: record, bot: bot, previous: prior, timer: timer)
    }
    let pin = PinnedConversationRecord(record)
    if let previous = prior, previous.isListed {
      if let old = PinnedConversationRecord(previous), old.position != pin?.position {
        try await remove(old.key)
      }
      let unlisted = !record.isListed
      if unlisted || ConversationIndexRecord.position(for: previous) != ConversationIndexRecord.position(for: record) {
        try await remove(ConversationIndexRecord(previous).key)
      }
      if let oldProject = ProjectConversationIndexRecord(previous),
         unlisted || oldProject.project != record.project
           || oldProject.position != ConversationIndexRecord.position(for: record) {
        try await remove(oldProject.key)
      }
    }
    try await run.tables().replace(try Document(encoding: record), in: try await table(.conversations))
    guard record.isListed else { return }
    if let pin { try await save(row: pin) }
    let index = ConversationIndexRecord(record)
    try await run.tables().replace(try Document(encoding: index), in: try await table(.conversationIndex))
    if let project = ProjectConversationIndexRecord(record) {
      try await run.tables().replace(try Document(encoding: project), in: try await table(.projectConversationIndex))
    }
  }

  /// Reads a bounded range of one account's archive without subscribing to older entries.
  func archivePage(owner: String, after: String?) async throws -> [AppDataRecord] {
    var conditions: [Condition] = [.equals("owner", owner), .equals("app", BrowserEntry.archive)]
    if let after {
      conditions.append(.compare(Comparison(column: "key", relation: .greater, value: .text(after))))
    }
    let query = Query(table: try await table(.appData), conditions: conditions,
      orders: [Order(column: "key")], limit: 50)
    return try await run.tables().queryPage(query).map { try $0.decode(AppDataRecord.self) }
  }

  /// The newest conversations inside a project without reading other projects.
  public func projectConversationPage(owner: String, project: String, size: Int) async throws -> [ConversationRecord] {
    let query = Query(table: try await table(.projectConversationIndex),
      conditions: [.equals("owner", owner), .equals("project", project)],
      orders: [Order(column: "position")], limit: size)
    return try await run.tables().queryPage(query)
      .map { try $0.decode(ProjectConversationIndexRecord.self).conversation }
  }

  /// Reads one strictly ordered cursor page without scanning unrelated rows
  /// into the client's replication read set.
  public func conversationPage(owner: String, after position: String?, size: Int) async throws -> [ConversationIndexRecord] {
    var conditions: [Condition] = [.equals("owner", owner)]
    if let position {
      conditions.append(.compare(Comparison(column: "position", relation: .greater, value: .text(position))))
    }
    let query = Query(table: try await table(.conversationIndex), conditions: conditions,
      orders: [Order(column: "position")], limit: size)
    return try await run.tables().queryPage(query).map { try $0.decode(ConversationIndexRecord.self) }
  }

  /// Include older pins on the first read without moving the date cursor.
  /// Subsequent pages can overlap these pins. The client merges them by ID.
  public func navigationPage(owner: String, after cursor: String?) async throws -> ConversationPage {
    let rows = try await conversationPage(owner: owner, after: cursor, size: 51)
    var records = rows.prefix(50).map(\.conversation)
    if cursor == nil {
      let query = Query(table: try await table(.pinnedConversations), conditions: [.equals("owner", owner)],
        orders: [Order(column: "position")], limit: 50)
      var seen = Set(records.map(\.conversation))
      for item in try await run.tables().queryPage(query) {
        let pin = try item.decode(PinnedConversationRecord.self).conversation
        if seen.insert(pin.conversation).inserted { records.append(pin) }
      }
    }
    return ConversationPage(conversations: records, next: rows.count > 50 ? rows[49].position : nil)
  }

  /// The newest `query.limit` of `owner`'s files that `query` includes,
  /// walking the files' `by-created` index from its newest end. Only the
  /// index and the files read are recorded, so a page holds its own rows,
  /// not every file the account stored.
  public func filesPage(owner: String, query: FilesQuery) async throws -> FilesPage {
    let found = try await run.tables().indexRows(
      try await table(.files), index: "by-created", equalTo: [.text(owner)], descending: true, limit: query.limit
    ) { row in query.includes(try row.decode(FileRecord.self)) }
    return FilesPage(files: try found.rows.map { try $0.decode(FileRecord.self) }, more: found.more)
  }

  /// Only the earliest due times, using the scheduler’s state and time index.
  public func dueTimers(at time: Int64) async throws -> [TimerRecord] {
    let query = Query(table: try await table(.timers),
      conditions: [.equals("state", TimerRecord.State.active),
        .compare(Comparison(column: "nextRun", relation: .lessOrEqual, value: .number(Number(time))))],
      orders: [Order(column: "nextRun")], limit: 128)
    return try await run.tables().query(query).map { try $0.decode(TimerRecord.self) }
  }

  /// Reads a cursor range from exactly one account and task filter.
  func taskPositions(owner: String, request: BotTaskQuery, size: Int) async throws -> [TaskPosition] {
    var conditions: [Condition] = [.equals("owner", owner), .equals("filter", request.filter.rawValue)]
    if let cursor = request.after {
      conditions.append(.compare(Comparison(column: "position", relation: .greater, value: .text(cursor))))
    }
    let query = Query(table: try await table(.botTasks), conditions: conditions,
      orders: [Order(column: "position")], limit: size)
    return try await run.tables().queryPage(query).map { try $0.decode(TaskPosition.self) }
  }

  /// State and position always move in the same transaction. Timer changes
  /// call this too, since the latest message can stay put across a reschedule.
  public func updateTimeline(for thread: ConversationRecord, bot: String,
                             previous: ConversationRecord?, timer: TimerRecord?) async throws {
    for filter in BotTaskFilter.allCases {
      let entry = TaskPosition(thread, bot: bot, filter: filter)
      let needed = switch filter {
      case .all: true
      case .running: thread.runState != .idle
      case .scheduled: timer?.target == .bot && timer?.state == .active
      }
      if let previous {
        let prior = TaskPosition(previous, bot: bot, filter: filter)
        if prior.key != entry.key || !needed { try await remove(prior.key) }
      }
      if needed { try await save(entry) }
    }
  }

  /// Deletes a conversation and its navigation index entry together.
  public func remove(_ key: ConversationRecord.Key) async throws {
    let prior = try await find(key)
    if let existing = prior, let bot = existing.botID, bot != BotRecord.chatID {
      for filter in BotTaskFilter.allCases { try await remove(TaskPosition(existing, bot: bot, filter: filter).key) }
    } else if let existing = prior, existing.isListed {
      if let pin = PinnedConversationRecord(existing) { try await remove(pin.key) }
      try await remove(ConversationIndexRecord(existing).key)
      if let project = ProjectConversationIndexRecord(existing) { try await remove(project.key) }
    }
    try await run.tables().delete(try await table(.conversations), primaryKey: key.values)
  }

  /// Deletes the row with this primary key, if there is one.
  public func remove<Key: HarmonyKey>(_ key: Key) async throws {
    if let message = key as? MessageRecord.Key { return try await remove(message) }
    try await remove(row: key)
  }

  /// Deletes the row alone, without what its type keeps in step with it.
  func remove<Key: HarmonyKey>(row key: Key) async throws {
    try await run.tables().delete(try await table(Key.Record.table), primaryKey: key.values)
  }

  /// Deletes every row of `Record`'s table that no longer decodes as
  /// `Record`, such as one written before a field's values changed, and
  /// returns how many it deleted. Every typed read of the table fails on such
  /// a row, so nothing else can ever remove it.
  ///
  /// The scan reads raw row keys rather than querying: a row with a field the
  /// schema does not know fails the query's own validation before any row can
  /// be decoded, which is exactly the row this exists to delete. Its primary
  /// key comes from the row's key bytes, so a row missing even key fields is
  /// removed all the same.
  public func removeUnreadable<Record: HarmonyRecord>(_ type: Record.Type) async throws -> Int {
    let table = try await self.table(Record.table)
    let prefix = try KeyEncoder.encodeTuple([.text("t"), .number(table.id)])
    var end = prefix
    while end.last == 0xff { end.removeLast() }
    if !end.isEmpty { end[end.count - 1] += 1 }
    var removed = 0
    for entry in try await run.scanKeys(from: prefix, to: end) where entry.key.starts(with: prefix) {
      guard case .document(let document) = try ValueCodec.decode(Data(entry.value)) else { continue }
      do {
        _ = try document.decode(Record.self)
      } catch is DecodingError {
        let tuple = try KeyDecoder.decodeTuple(entry.key)
        try await run.tables().delete(table, primaryKey: Array(tuple.dropFirst(2)))
        removed += 1
      }
    }
    return removed
  }

  /// Whether this database has `table`: the server always has every table,
  /// a replica only those sync gave it.
  public func has(_ table: HarmonyTable) async throws -> Bool {
    try await run.tables().table(named: table.name) != nil
  }

  /// The durable streams of this run.
  public func streams() async -> DurableStreams { await run.streams() }

  private func table(_ table: HarmonyTable) async throws -> Table {
    guard let found = try await run.tables().table(named: table.name) else {
      throw FunctionFailure.missingTable(table.name)
    }
    return found
  }
}

extension Condition {
  /// `column = value`.
  public static func equals(_ column: String, _ value: Value) -> Condition {
    .compare(Comparison(column: column, relation: .equal, value: value))
  }

  /// `column = text`.
  public static func equals(_ column: String, _ text: String) -> Condition {
    .equals(column, .text(text))
  }

  /// `column = case`, for a text-backed enum column.
  public static func equals<State: RawRepresentable>(_ column: String, _ state: State) -> Condition where State.RawValue == String {
    .equals(column, .text(state.rawValue))
  }
}
