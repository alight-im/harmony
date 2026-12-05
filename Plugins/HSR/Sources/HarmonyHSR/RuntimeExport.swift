#if os(macOS) || os(Linux)
import Foundation
import HarmonyLocations
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension HSRCapabilityRouter {
  /// Only the host knows which Work folder will receive the archive. Keep
  /// paths out of the request and verify the actual folder before starting ABS.
  func runtimeExport(_ request: HSRKCode.DownloadRuntime) throws -> HSRProcessRequest {
    guard request.confirmed else {
      throw HSRToolError.missingArgument("the person's approval to export this private SDK into the current Work folder")
    }
    let digest = try HSRKCodeOutpost.runtimeDigest(request.digest)
    let folder = workFolder.standardizedFileURL.resolvingSymlinksInPath()
    let files = FileManager.default
    let attributes = try files.attributesOfItem(atPath: folder.path)
    guard folder == workFolder, attributes[.type] as? FileAttributeType == .typeDirectory,
          let owner = attributes[.ownerAccountID] as? NSNumber, owner.uint32Value == geteuid(),
          let mode = attributes[.posixPermissions] as? NSNumber, mode.intValue & 0o777 == 0o700,
          HSRPrivateFolders.contained(in: folder) == nil else {
      throw HSRToolError.missingArgument("a dedicated Work folder owned by you with permissions 0700")
    }
    let shared: Set<String> = [
      "public", "shared", "sites", "public_html", "www", "wwwroot", "cloudstorage", "mobile documents",
      "dropbox", "google drive", "onedrive", HarmonyLocations.stateName,
    ]
    let source = [".git", ".hg", ".svn", ".cairn", ".cairnignore", ".gitignore", "MAP-INTERNAL.md",
                  "Package.swift", "kcode.klist", "package.kira"]
    // A home can contain global .cairn and .gitignore configuration.
    let homes = [HarmonyLocations.home, HarmonyLocations.accountHome].map { $0.resolvingSymlinksInPath().path }
    // Inspect ancestors only. A subfolder inside a checkout is still a checkout.
    var parent = folder
    while parent.pathComponents.count > 1 {
      let name = parent.lastPathComponent.lowercased()
      let home = homes.contains(parent.path)
      let checkout = source.contains { marker in
        if home && (marker == ".cairn" || marker == ".gitignore") { return false }
        return files.fileExists(atPath: parent.appending(component: marker).path)
      }
      guard !shared.contains(name), !name.hasPrefix("onedrive - "), !checkout else {
        throw HSRToolError.missingArgument("a private Work folder outside source checkouts and shared or synced locations")
      }
      parent.deleteLastPathComponent()
    }
    // ABS opens the destination directory without following links and publishes
    // a verified 0600 file only if no entry already occupies its name.
    return HSRProcessRequest(
      executable: "abs", arguments: ["runtime", "download", digest, digest + ".absruntime"],
      directory: ".", showsOutput: false, readOnly: false)
  }
}
#endif
