import Foundation
import HarmonyCore

extension HarmonyConnection {
  /// The folders in `path` on computer `device`, whose machine id is
  /// `machine`; the home folder for a nil `path` (``FolderListing``). Only
  /// the person's app asks this.
  ///
  /// - Throws: ``FolderListingError``, or the server's refusal for a computer
  ///   which is offline.
  /// - Parameter checkOnly: Check the resolved path and access without reading its children.
  public func folders(on device: String, machine: String, in path: String?, checkOnly: Bool = false) async throws -> FolderListing.Answer {
    let bytes = try await withThrowingTaskGroup(of: Data.self) { group in
      group.addTask { try await self.folderBytes(device: device, machine: machine, path: path, checkOnly: checkOnly) }
      group.addTask {
        try await Task.sleep(for: .seconds(FolderListing.seconds + 5))
        throw FolderListingError.noAnswer
      }
      defer { group.cancelAll() }
      guard let first = try await group.next() else { throw FolderListingError.noAnswer }
      return first
    }
    // A tunnel which does not know the request answers an HSR error.
    guard FolderListing.matches(bytes) else { throw FolderListingError.outdated }
    return try FolderListing.decode(FolderListing.Answer.self, from: bytes)
  }

  private func folderBytes(device: String, machine: String, path: String?, checkOnly: Bool) async throws -> Data {
    let call = UUID().uuidString.lowercased()
    do {
      try await listFolders(TunnelFolderList(call: call, device: device, path: path, checkOnly: checkOnly, at: Minter.system.now()))
    } catch let error where FolderListingError.isMissingFunction(error) {
      // A server from before the listing had a function of its own takes it
      // as a forwarded call.
      return try await relayToMachine(
        machine, request: try FolderListing.encode(FolderListing.Request(path: path, checkOnly: checkOnly)), conversation: nil,
        timeout: FolderListing.seconds, now: { Minter.system.now() })
    }
    return try await hostAnswer(to: call, on: machine, within: .seconds(FolderListing.seconds + 5))
  }
}

/// Why a computer's folders were not listed.
public enum FolderListingError: LocalizedError, Equatable {
  case noAnswer
  case outdated

  public var errorDescription: String? {
    switch self {
    case .noAnswer: "The computer didn't answer."
    case .outdated: "Harmony on that computer needs an update to list its folders."
    }
  }

  /// Whether a server refused a function it does not have.
  static func isMissingFunction(_ error: any Error) -> Bool {
    guard case HarmonyError.refused(let reason) = error else { return false }
    return reason.hasPrefix("NoSuchFunction")
  }
}
