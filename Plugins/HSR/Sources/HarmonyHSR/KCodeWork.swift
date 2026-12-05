#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Controls for one Work conversation. The caller binds the relay to its
/// account, conversation and computer. The plugin checks every request
/// again before KCode resolves the Work folder and job ownership.
public struct KCodeWork: Sendable {
  private let relay: @Sendable (Data) async throws -> Data

  /// Route requests through the same authenticated tunnel as Work scripts.
  public init(relay: @escaping @Sendable (Data) async throws -> Data) {
    self.relay = relay
  }

  /// Forwarded workflows and job actions must never use a temporary folder if Work lost
  /// its mount or the owner removed the selected folder.
  public static func needsFolder(_ bytes: Data) throws -> Bool {
    let request = try HSRWire.decode(HSRHostRequest.self, from: bytes)
    guard request.plugin == "kcode" else { return false }
    if HSRKCodeWorkflow.Operation(rawValue: request.operation) != nil { return true }
    if HSRKCodeJobCommand.Operation(rawValue: request.operation) != nil { return true }
    switch HSRKCodeAdministration.Operation(rawValue: request.operation) {
    case .workflows, .createWorkflow, .registerOutpost, .syncOutpost, .uploadRuntime, .importRuntime, .prepareDeviceData: return true
    default: return false
    }
  }

  /// Recent jobs in this folder, without log contents.
  public func jobs() async throws -> [HSRKCode.Job] {
    try await submit(.jobs, "")
  }

  /// Progress for the selected job only.
  public func status(_ id: String) async throws -> HSRKCode.Job {
    let job: HSRKCode.Job = try await submit(.status, id)
    guard job.id == id else { throw HSRToolError.missingArgument("the matching KCode job status") }
    return job
  }

  /// Read the bounded log snapshot on demand.
  public func logs(_ id: String) async throws -> String {
    try await text(submit(.logs, id))
  }

  /// Acknowledgement only. Read status to see when the job has stopped.
  public func cancel(_ id: String) async throws {
    _ = try await text(submit(.cancel, id))
  }

  /// One named member of the submitting computer's pool, in scheduling order.
  public struct Outpost: Sendable, Equatable {
    /// Validated MeshScale name, never an address or shell argument.
    public let name: String
    /// Current readiness reported by ABS.
    public let status: String
  }

  /// Read the paired pool, preserving its order and rejecting unexpected rows.
  public func outposts() async throws -> [Outpost] {
    let listing = try await text(manage(.outpostStatus, ""))
    var seen: Set<String> = []
    return try listing.split(whereSeparator: \.isNewline).map { row in
      let columns = row.split(separator: " ", maxSplits: 1)
      guard columns.count == 2, seen.count < 31, seen.insert(String(columns[0])).inserted else {
        throw HSRToolError.missingArgument("a distinct paired outpost and status")
      }
      return Outpost(name: try HSRKCodeOutpost.peer(String(columns[0])), status: String(columns[1]))
    }
  }

  /// Move a clean outpost to this Work folder's pinned Cairn revision.
  public func sync(_ request: HSRKCode.SyncOutpost) async throws -> String {
    try await text(manage(.syncOutpost, request))
  }

  /// Replace the saved scheduling order only after reviewing the entire pool.
  public func connect(_ request: HSRKCode.ConnectOutposts) async throws -> String {
    try await text(manage(.connectOutposts, request))
  }

  /// Show this computer's public ABS identity for comparison during pairing.
  public func identity() async throws -> String {
    try await text(manage(.absIdentity, ""))
  }

  /// Trust one verified peer identity on the submitting computer.
  public func trust(_ request: HSRKCode.TrustPeer) async throws -> String {
    try await text(manage(.trustPeer, request))
  }

  /// Only the workflow names in the active Work folder, without absolute paths.
  public func workflows() async throws -> [String] {
    let names: [String] = try await manage(.workflows, "")
    return try names.map(HSRKCodeWorkflow.checkedName)
  }

  /// Installed SDKs on one paired outpost.
  public func runtimes(on outpost: String) async throws -> String {
    try await text(manage(.runtimes, outpost))
  }

  /// Restore a verified SDK from the submitting computer's active account.
  public func restore(_ selection: HSRKCode.RestoreRuntime) async throws -> String {
    try await text(manage(.restoreRuntime, selection))
  }

  /// Return the verified digest of a new iPhoneOS data SDK built from Work.
  public func prepareDeviceData(_ selection: HSRKCode.PrepareDeviceData) async throws -> String {
    let receipt = try await text(manage(.prepareDeviceData, selection))
    let fields = receipt.split(whereSeparator: \.isWhitespace)
    guard fields.count == 2, fields[0] != selection.digest else {
      throw HSRToolError.missingArgument("a distinct iOS data SDK receipt")
    }
    _ = try HSRKCodeOutpost.sdkID(String(fields[1]))
    return try HSRKCodeOutpost.runtimeDigest(String(fields[0]))
  }

  /// Run one approved workflow in the background.
  public func start(_ request: HSRKCode.StartWorkflow) async throws -> String {
    try await submit(.startWorkflow, request)
  }

  /// Submit a build and return KCode's receipt without waiting for compilation.
  public func start(_ request: HSRKCode.ABSBuild) async throws -> String {
    try await submit(.startABSBuild, request)
  }

  /// Submit a focused test and return KCode's receipt.
  public func start(_ request: HSRKCode.ABSTest) async throws -> String {
    try await submit(.startABSTest, request)
  }

  private func text(_ result: HSRCommandResult) throws -> String {
    guard result.succeeded else { throw HSRPluginCallError.answeredWithError(result.description) }
    return result.output
  }

  private func manage<Answer: Decodable>(
    _ operation: HSRKCodeAdministration.Operation, _ value: some Encodable
  ) async throws -> Answer {
    let payload = try HSRWire.encode(value)
    _ = try HSRKCodeAdministration(operation: operation, payload: payload)
    return try await send(operation.rawValue, payload: payload)
  }

  private func submit<Answer: Decodable>(
    _ operation: HSRKCodeJobCommand.Operation, _ value: some Encodable
  ) async throws -> Answer {
    let payload = try HSRWire.encode(value)
    _ = try HSRKCodeJobCommand(operation: operation, payload: payload)
    return try await send(operation.rawValue, payload: payload)
  }

  private func send<Answer: Decodable>(_ operation: String, payload: Data) async throws -> Answer {
    try Task.checkCancellation()
    let bytes = try HSRRemoteCall.request(plugin: "kcode", operation: operation, payload: payload, appID: "kcode")
    let answer = try await relay(bytes)
    return try HSRWire.decode(Answer.self, from: HSRRemoteCall.payload(of: answer))
  }
}
