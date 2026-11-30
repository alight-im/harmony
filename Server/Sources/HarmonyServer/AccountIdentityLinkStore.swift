import HarmonyAuth
import HarmonyCore
import HarmonyWorker
import Logging

/// Keeps Alight Account links in the server-only `account_identities` table
/// (docs/DATA.md, Sign-in).
struct AccountIdentityLinkStore: AlightAccountLinkStore {
  let links: AccountIdentityLinks

  func link(issuer: String, subject: String) async throws -> AlightAccountLink? {
    try await links.find(AccountIdentityRecord.Key(issuer: issuer, subject: subject)).map(Self.link)
  }

  func save(_ link: AlightAccountLink) async throws -> AlightAccountLink {
    let record = AccountIdentityRecord(
      issuer: link.issuer, subject: link.subject, owner: link.owner,
      linked: link.kind == .operatorLink ? .operatorLink : .new, created: link.created)
    return Self.link(try await links.link(record))
  }

  /// Writes the operator's links (`HARMONY_ACCOUNT_LINKS`) for `issuer`,
  /// each once: a subject that already has a link keeps it, and a link to
  /// another account is refused and logged, never overwritten.
  func writeOperatorLinks(_ operatorLinks: AlightAccountOperatorLinks, issuer: String, at created: Int64, logger: Logger) async {
    for pair in operatorLinks.links {
      let wanted = AlightAccountLink(issuer: issuer, subject: pair.subject, owner: pair.owner, kind: .operatorLink, created: created)
      do {
        let held = try await save(wanted)
        if held.owner == pair.owner {
          logger.notice(
            "operator account link holds",
            metadata: ["subject": "\(pair.subject)", "account": "\(pair.owner)", "linked": "\(held.kind.rawValue)"])
        } else {
          logger.error(
            "operator account link refused: the subject already signs in as another account",
            metadata: ["subject": "\(pair.subject)", "wanted": "\(pair.owner)", "held": "\(held.owner)"])
        }
      } catch {
        logger.error("operator account link failed", metadata: ["subject": "\(pair.subject)", "error": "\(error)"])
      }
    }
  }

  private static func link(_ record: AccountIdentityRecord) -> AlightAccountLink {
    AlightAccountLink(
      issuer: record.issuer, subject: record.subject, owner: record.owner,
      kind: record.linked == .operatorLink ? .operatorLink : .new, created: record.created)
  }
}

/// Keeps the Alight programs of each account's last token in `account_programs`.
struct AccountProgramsStore: AlightAccountProgramsStore {
  let links: AccountIdentityLinks

  func save(programs: [String], of owner: String, at: Int64) async throws {
    try await links.save(programs: programs, of: owner, at: at)
  }
}
