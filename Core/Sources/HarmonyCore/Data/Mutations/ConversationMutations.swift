import Foundation
import KwiftDB

/// `harmony-conversation-save`, `-delete` and `-read`.
enum ConversationMutations {
  static let save = MutationFunction(name: HarmonyMutationName.conversationSave.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let save = try Check.arguments(ConversationSave.self, from: arguments)
    try Check.id(save.conversation, "conversation")
    guard BotRecord.id(forConversation: save.conversation) == nil else {
      throw FunctionFailure.refused("change a Bot through its definition")
    }
    let rows = HarmonyRows(run)
    var record: ConversationRecord
    if let existing = try await rows.find(ConversationRecord.Key(owner: owner, conversation: save.conversation)) {
      record = existing
    } else {
      guard let title = save.title else {
        throw FunctionFailure.refused("a new conversation needs a title")
      }
      record = ConversationRecord(
        owner: owner, conversation: save.conversation, title: title,
        created: save.at, updated: save.at
      )
    }
    if save.project != nil {
      record.project = try await rows.project(save.project, owner: owner)
    }
    if let title = save.title {
      guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw FunctionFailure.refused("a conversation needs a title")
      }
      record.title = title
    }
    if let kind = save.kind { record.kind = kind }
    if let pinned = save.pinned { record.pinned = pinned ? save.at : nil }
    if let archived = save.archived { record.archived = archived ? save.at : nil }
    if let route = save.modelRoute { record.modelRoute = route.v2 }
    if let thinking = save.thinking { record.thinking = thinking.isEmpty ? nil : thinking }
    if let leaf = save.activeLeaf {
      guard record.coldBlob == nil else {
        throw FunctionFailure.refused("conversation is archived in cold storage; hydrate first")
      }
      guard try await rows.find(MessageRecord.Key(owner: owner, conversation: save.conversation, message: leaf)) != nil else {
        throw FunctionFailure.refused("no such message")
      }
      record.activeLeaf = leaf
    }
    if let folder = save.folder { record.folder = folder.isEmpty ? nil : folder }
    if let bashMode = save.bashMode {
      if bashMode { try await BashModeAccess.check(owner: owner, rows: rows) }
      record.bashMode = bashMode ? true : nil
    }
    if save.keep == true { record.temporary = nil }
    record.updated = save.at
    try await rows.save(record)
    return try Check.answer(record)
  }

  static let delete = MutationFunction(name: HarmonyMutationName.conversationDelete.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ConversationTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    guard BotRecord.id(forConversation: target.conversation) == nil else {
      throw FunctionFailure.refused("a Bot thread belongs to its definition")
    }
    let messages = try await rows.all(MessageRecord.self,
      where: [.equals("owner", owner), .equals("conversation", target.conversation)]
    )
    for message in messages {
      try await rows.remove(MessageRecord.Key(owner: owner, conversation: target.conversation, message: message.message))
    }
    try await rows.remove(ConversationRecord.Key(owner: owner, conversation: target.conversation))
    return .bool(true)
  }

  static let read = MutationFunction(name: HarmonyMutationName.conversationRead.rawValue) { run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ConversationTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: target.conversation)) else {
      throw FunctionFailure.refused("no such conversation")
    }
    guard record.unread else { return .bool(false) }
    record.unread = false
    try await rows.save(record)
    return .bool(true)
  }

  /// Clears a conversation's `failure` and `unsent`, on every device at once.
  static let dismissFailure = MutationFunction(name: HarmonyMutationName.conversationDismissFailure.rawValue) {
    run, caller, arguments in
    let owner = try caller.owner
    let target = try Check.arguments(ConversationTarget.self, from: arguments)
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(ConversationRecord.Key(owner: owner, conversation: target.conversation)) else {
      throw FunctionFailure.refused("no such conversation")
    }
    guard record.failure != nil || record.unsent != nil else { return .bool(false) }
    record.failure = nil
    record.unsent = nil
    record.updated = target.at
    try await rows.save(record)
    return .bool(true)
  }
}
