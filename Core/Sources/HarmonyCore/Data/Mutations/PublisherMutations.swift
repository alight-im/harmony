import Foundation
import KwiftDB

/// Publishers' mutations (docs/DATA.md, Publishers).
enum PublisherMutations {
  /// `harmony-publisher-rename`: gives a publisher the name every App it
  /// publishes shows. Only its members and the server's owner may.
  static let rename = MutationFunction(name: HarmonyMutationName.publisherRename.rawValue, speculative: false) {
    run, caller, arguments in
    let owner = try caller.owner
    let rename = try Check.arguments(PublisherRename.self, from: arguments)
    let name = rename.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.count <= 60 else { throw FunctionFailure.refused("a publisher's name is 1 to 60 characters") }
    let rows = HarmonyRows(run)
    guard var record = try await rows.find(PublisherRecord.Key(publisher: rename.publisher)) else {
      throw FunctionFailure.refused("no publisher \(rename.publisher)")
    }
    guard try await mayRename(record, owner, rows) else {
      throw FunctionFailure.refused("only \(record.name)'s members may rename it")
    }
    record.name = name
    record.updated = rename.at
    try await rows.save(record)
    return .text(record.publisher)
  }

  /// Whether `owner` may rename `publisher`: a member, or the server's owner.
  static func mayRename(_ publisher: PublisherRecord, _ owner: String, _ rows: HarmonyRows) async throws -> Bool {
    if publisher.members.contains(owner) { return true }
    return try await rows.find(AccountRecord.Key(owner: owner))?.serverOwner == true
  }
}
