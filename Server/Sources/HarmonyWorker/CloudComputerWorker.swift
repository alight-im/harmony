import Foundation
import HarmonyCore
import KwiftDB
import Logging

/// Makes each account's Cloud sandbox match what the person asked for
/// (docs/DATA.md, Where a conversation works): made and resumed for
/// `running`, paused for `paused`, deleted for `deleted`.
///
/// It reads only rows with work pending (the `work` index), so a pass costs
/// the changes waiting, never the number of accounts.
public struct CloudComputerWorker: Sendable {
  /// How often pending rows are read.
  static let interval: Duration = .seconds(1)
  private static let logger = Logger(label: "harmony.cloud")

  let server: SyncServer
  let database: Database
  let sandboxes: any CloudSandboxes
  /// The token issuer of the Alight Account identities a delegation is asked
  /// for; nil takes an account's first identity.
  let alightIssuer: String?
  /// Whether this instance acts: one member of a group does, so two never
  /// make a sandbox for the same person at once.
  let isResponsible: @Sendable () async -> Bool
  var now: @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }

  public init(
    server: SyncServer, database: Database, sandboxes: any CloudSandboxes, alightIssuer: String?,
    isResponsible: @escaping @Sendable () async -> Bool
  ) {
    self.server = server
    self.database = database
    self.sandboxes = sandboxes
    self.alightIssuer = alightIssuer
    self.isResponsible = isResponsible
  }

  /// Settles pending rows every ``interval`` until cancelled.
  public func run() async {
    while !Task.isCancelled {
      await pass()
      do { try await Task.sleep(for: Self.interval) } catch { return }
    }
  }

  /// One pass over the rows with work pending.
  public func pass() async {
    guard await isResponsible() else { return }
    let pending: [CloudComputerRecord]
    do {
      pending = try await WorkerReads.read(database) { rows in
        try await rows.all(CloudComputerRecord.self, where: [.equals("work", CloudComputerRecord.pendingWork)])
      }
    } catch {
      Self.logger.error("pending Cloud computers not read", metadata: ["error": "\(error)"])
      return
    }
    for record in pending { await settle(record) }
  }

  /// Acts on one account's sandbox and records where it left it.
  func settle(_ record: CloudComputerRecord) async {
    let update: CloudComputerUpdate
    do {
      update = try await act(on: record)
    } catch {
      Self.logger.error(
        "Cloud computer change failed",
        metadata: ["owner": "\(record.owner)", "desired": "\(record.desired.rawValue)", "error": "\(error)"])
      update = CloudComputerUpdate(
        owner: record.owner, desired: record.desired, state: .failed, sandbox: record.sandbox,
        error: "\(error)", at: now())
    }
    do {
      try await server.call(.cloudUpdate, update)
    } catch {
      Self.logger.error("Cloud computer state not saved", metadata: ["owner": "\(record.owner)", "error": "\(error)"])
    }
  }

  private func act(on record: CloudComputerRecord) async throws -> CloudComputerUpdate {
    let existing = try await sandbox(of: record)
    func done(_ state: CloudComputerState, _ sandbox: CloudSandbox?) -> CloudComputerUpdate {
      CloudComputerUpdate(
        owner: record.owner, desired: record.desired, state: state, sandbox: sandbox?.id, error: nil, at: now())
    }
    switch record.desired {
    case .running:
      if let existing {
        return done(.running, existing.state == .paused ? try await sandboxes.resume(existing.id) : existing)
      }
      guard let subject = try await alightSubject(of: record.owner) else { throw CloudComputerFailure.noIdentity }
      let delegation = try await sandboxes.delegation(for: subject)
      return done(.running, try await sandboxes.create(subject: record.owner, delegation: delegation))
    case .paused:
      guard let existing else { return done(.none, nil) }
      return done(.paused, existing.state == .running ? try await sandboxes.pause(existing.id) : existing)
    case .deleted:
      if let existing { try await sandboxes.delete(existing.id) }
      return done(.none, nil)
    }
  }

  /// The account's sandbox: the one the row names, else the first made for it.
  private func sandbox(of record: CloudComputerRecord) async throws -> CloudSandbox? {
    let all = try await sandboxes.sandboxes(of: record.owner)
    return all.first { $0.id == record.sandbox } ?? all.first
  }

  /// The Alight Account subject the account signs in with, for the Cloud's
  /// delegated identity.
  private func alightSubject(of owner: String) async throws -> String? {
    let identities = try await WorkerReads.read(database) { rows in
      try await rows.all(AccountIdentityRecord.self, where: [.equals("owner", owner)])
    }
    let issuer = alightIssuer
    return (identities.first { issuer == nil || $0.issuer == issuer } ?? identities.first)?.subject
  }
}

/// Why a Cloud computer could not be made.
enum CloudComputerFailure: Error, CustomStringConvertible {
  case noIdentity

  var description: String {
    switch self {
    case .noIdentity: "The account has no Alight Account identity to sign its Cloud in with."
    }
  }
}
