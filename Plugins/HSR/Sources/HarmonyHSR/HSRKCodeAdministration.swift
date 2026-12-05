#if canImport(FoundationEssentials)
  import FoundationEssentials
#else
  import Foundation
#endif

/// Validates KCode management calls on the plugin side, including calls
/// sent directly over the ABI without using the generated script module.
public struct HSRKCodeAdministration: Sendable {
  /// Only named KCode actions can reach a host executable.
  public enum Operation: String, Sendable, CaseIterable {
    case absIdentity, trustPeer, registerOutpost, installOutpost, connectOutposts, outpostStatus, syncOutpost
    case runtimes, cloudRuntimes, cloudRuntime, latestRuntime, uploadRuntime, importRuntime, restoreRuntime
    case workflows, createWorkflow, prepareDeviceData
  }

  /// Process to submit to the host. Even metadata can expose private account
  /// details, so no operation grants Bot access or streams live output.
  public let process: HSRProcessRequest

  /// Build a confined invocation without exposing a shell, environment or file argument.
  public init(operation: Operation, payload: Data) throws {
    typealias Outpost = HSRKCodeOutpost
    func requireApproval(_ confirmed: Bool) throws {
      guard confirmed else {
        throw HSRToolError.missingArgument("the person's confirmation for \(operation.rawValue)")
      }
    }
    var directory = "."
    var executable = "abs"
    let arguments: [String]
    switch operation {
    case .absIdentity, .outpostStatus, .workflows:
      guard try HSRWire.decode(String.self, from: payload).isEmpty else {
        throw HSRToolError.missingArgument("an empty request for \(operation.rawValue)")
      }
      if operation == .workflows {
        executable = "kcode"
        arguments = ["workflow", "--list", "--kten"]
      } else {
        arguments = [operation == .absIdentity ? "identity" : "status"]
      }
    case .createWorkflow:
      let request = try HSRWire.decode(HSRKCode.CreateWorkflow.self, from: payload)
      try requireApproval(request.confirmed)
      executable = "kcode"
      arguments = ["workflow", "--create", try HSRKCodeWorkflow.checkedName(request.name)]
    case .trustPeer:
      let request = try HSRWire.decode(HSRKCode.TrustPeer.self, from: payload)
      try requireApproval(request.confirmed)
      guard request.publicKey.utf8.count == 44, let data = Data(base64Encoded: request.publicKey),
            data.count == 32, data.base64EncodedString() == request.publicKey else {
        throw HSRToolError.missingArgument("the peer's verified ABS public key from absIdentity()")
      }
      arguments = ["trust", try Outpost.peer(request.peer), request.publicKey]
    case .registerOutpost:
      try requireApproval(HSRWire.decode(Bool.self, from: payload))
      arguments = ["register", "."]
    case .installOutpost:
      let request = try HSRWire.decode(HSRKCode.InstallOutpost.self, from: payload)
      try requireApproval(request.confirmed)
      arguments = ["install-service", try Outpost.peer(request.client)] + (request.allowEdits ? ["--allow-edits"] : [])
    case .connectOutposts:
      let request = try HSRWire.decode(HSRKCode.ConnectOutposts.self, from: payload)
      try requireApproval(request.confirmed)
      guard (1...31).contains(request.outposts.count), Set(request.outposts).count == request.outposts.count else {
        throw HSRToolError.missingArgument("between one and 31 distinct trusted MeshScale outposts")
      }
      arguments = ["connect"] + (try request.outposts.map(Outpost.peer))
    case .syncOutpost:
      let request = try HSRWire.decode(HSRKCode.SyncOutpost.self, from: payload)
      try requireApproval(request.confirmed)
      arguments = ["sync", try Outpost.peer(request.outpost)]
    case .runtimes:
      let peer = try HSRWire.decode(String.self, from: payload)
      arguments = ["runtime", "list", try Outpost.peer(peer)]
    case .cloudRuntimes:
      let cursor = try HSRWire.decode(String.self, from: payload)
      if !cursor.isEmpty {
        guard cursor.utf8.count <= 1024, let data = Data(base64Encoded: cursor), data.base64EncodedString() == cursor else {
          throw HSRToolError.missingArgument("a next cursor from cloudRuntimes()")
        }
      }
      arguments = ["runtime", "cloud"] + (cursor.isEmpty ? [] : ["--before", cursor])
    case .latestRuntime:
      let platform = try HSRWire.decode(HSRKCode.RuntimePlatform.self, from: payload)
      arguments = ["runtime", "latest", platform.rawValue]
    case .cloudRuntime:
      let digest = try HSRWire.decode(String.self, from: payload)
      arguments = ["runtime", "show", try Outpost.runtimeDigest(digest)]
    case .uploadRuntime:
      let request = try HSRWire.decode(HSRKCode.UploadRuntime.self, from: payload)
      try requireApproval(request.confirmed)
      // The host resolves this directory under Work. Never pass a script-supplied
      // path as an argument where a symlink could bypass the host's check.
      directory = try Outpost.folder(request.bundle)
      guard directory.hasSuffix(".artifactbundle") else {
        throw HSRToolError.missingArgument("a Swift SDK .artifactbundle folder in Work")
      }
      arguments = ["runtime", "upload", try Outpost.peer(request.outpost), try Outpost.sdkID(request.sdkID), "."]
    case .importRuntime:
      let request = try HSRWire.decode(HSRKCode.ImportRuntime.self, from: payload)
      try requireApproval(request.confirmed)
      let source = try Outpost.folder(request.source)
      if source.hasSuffix(".artifactbundle") {
        directory = source
        let selection = try request.sdkID.map { ["--sdk-id", try Outpost.sdkID($0)] } ?? []
        arguments = ["runtime", "import", "."] + selection
      } else {
        // The host confines the parent to Work. ABS opens only a regular,
        // non-linked archive and verifies the copy before any upload.
        var parts = source.utf8.split(separator: 47, omittingEmptySubsequences: false)
          .map { String(decoding: $0, as: UTF8.self) }
        guard request.sdkID == nil, let file = parts.popLast(), file.hasSuffix(".absruntime"),
              file != ".absruntime", !file.hasPrefix("-"), file.utf8.count <= 255,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
          throw HSRToolError.missingArgument("an .absruntime archive or .artifactbundle folder in Work")
        }
        directory = parts.isEmpty ? "." : parts.joined(separator: "/")
        arguments = ["runtime", "import", file]
      }
    case .prepareDeviceData:
      let request = try HSRWire.decode(HSRKCode.PrepareDeviceData.self, from: payload)
      try requireApproval(request.confirmed)
      executable = "kcode"
      arguments = try ["sdk", "device-data", "--outpost", Outpost.peer(request.outpost),
                       "--runtime", Outpost.runtimeDigest(request.digest), "--quiet"]
        + Outpost.options(jobs: request.jobs, edits: request.includeGraphEdits ? .graph : .none)
    case .restoreRuntime:
      let request = try HSRWire.decode(HSRKCode.RestoreRuntime.self, from: payload)
      try requireApproval(request.confirmed)
      arguments = ["runtime", "restore", try Outpost.peer(request.outpost), try Outpost.runtimeDigest(request.digest)]
    }
    process = HSRProcessRequest(executable: executable, arguments: arguments, directory: directory,
                                showsOutput: false, readOnly: false)
  }

  /// Read KCode’s typed list without transmitting absolute paths or parsing display text.
  public static func workflowNames(_ result: HSRCommandResult) throws -> [String] {
    guard result.succeeded else { throw HSRPluginCallError.answeredWithError(result.description) }
    let rows = result.output.split(maxSplits: 1, whereSeparator: \.isWhitespace)
    guard rows.count == 1, let bytes = Data(base64Encoded: String(rows[0])) else {
      throw HSRToolError.missingArgument("KCode’s encoded workflow names")
    }
    let names = try HSRWire.decode([String].self, from: bytes)
    guard Set(names).count == names.count else { throw HSRToolError.invalidName("workflow") }
    return try names.map(HSRKCodeWorkflow.checkedName)
  }
}
