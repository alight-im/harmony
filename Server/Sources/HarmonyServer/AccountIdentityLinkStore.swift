import HarmonyAuth
import HarmonyCore
import HarmonyWorker

/// Keeps Alight Account links in the server-only `account_identities` table
/// (docs/DATA.md, Sign-in).
struct AccountIdentityLinkStore: AlightAccountLinkStore {
  let links: AccountIdentityLinks

  func link(issuer: String, subject: String) async throws -> AlightAccountLink? {
    try await links.find(AccountIdentityRecord.Key(issuer: issuer, subject: subject)).map(Self.link)
  }

  func save(_ link: AlightAccountLink) async throws -> AlightAccountLink {
    let record = AccountIdentityRecord(
      issuer: link.issuer, subject: link.subject, owner: link.owner, email: link.email,
      linked: link.kind == .clerkEmail ? .clerkEmail : .new, created: link.created)
    return Self.link(try await links.link(record))
  }

  private static func link(_ record: AccountIdentityRecord) -> AlightAccountLink {
    AlightAccountLink(
      issuer: record.issuer, subject: record.subject, owner: record.owner, email: record.email,
      kind: record.linked == .clerkEmail ? .clerkEmail : .new, created: record.created)
  }
}
