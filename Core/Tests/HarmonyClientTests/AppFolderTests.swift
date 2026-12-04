import Foundation
import HarmonyClient
import HarmonyCore
import Testing

/// A device downloads an App package only when it holds no package with
/// that hash (PLUGIN_ARCHITECTURE.md, Every device holds only its installed
/// Apps).
@Suite("App folder")
struct AppFolderTests {
  /// Serves packages by hash and counts what it served.
  actor Server {
    struct Missing: Error {}

    private(set) var downloads: [String] = []
    private var packages: [String: Data] = [:]

    /// Offers `data` and answers its hash.
    func offer(_ data: Data) -> String {
      let hash = AppPackageHash.of(data)
      packages[hash] = data
      return hash
    }

    func download(app: String, sha256: String) throws -> Data {
      downloads.append(sha256)
      guard let data = packages[sha256] else { throw Missing() }
      return data
    }
  }

  private static func listing(_ app: String, sha256: String, enabled: Bool = true) -> AppListing {
    AppListing(
      app: app, version: "26.12.3", sha256: sha256,
      details: AppDetails(
        name: app, summary: "", description: "", publisher: "studio", icon: nil, hasUI: false, hasPlugin: true,
        hasHelper: false, functions: []),
      installed: true, enabled: enabled, builtIn: false, versions: ["26.12.3"], sections: [])
  }

  private static func folder(_ server: Server) -> (AppFolder, URL) {
    let directory = FileManager.default.temporaryDirectory.appending(
      path: "app-folder-\(UUID().uuidString)", directoryHint: .isDirectory)
    return (AppFolder(directory: directory, download: { try await server.download(app: $0, sha256: $1) }), directory)
  }

  @Test("installing a hash the device already holds downloads nothing")
  func secondInstallDownloadsNothing() async throws {
    let server = Server()
    let hash = await server.offer(Data("notes package".utf8))
    let (folder, directory) = Self.folder(server)
    defer { remove(directory) }

    await folder.sync([Self.listing("notes", sha256: hash)], synced: true)
    await folder.sync([Self.listing("notes", sha256: hash)], synced: true)
    // A listing the server has not confirmed yet, without the App, takes nothing away.
    await folder.sync([], synced: false)
    await folder.sync([Self.listing("notes", sha256: hash)], synced: false)

    #expect(await server.downloads == [hash])
    #expect(try Data(contentsOf: AppFolder.file(of: "notes", in: directory)) == Data("notes package".utf8))
  }

  @Test("a package put aside comes back without a download")
  func keptPackageComesBack() async throws {
    let server = Server()
    let first = await server.offer(Data("notes 1".utf8))
    let second = await server.offer(Data("notes 2".utf8))
    let (folder, directory) = Self.folder(server)
    defer { remove(directory) }

    await folder.sync([Self.listing("notes", sha256: first)], synced: true)
    // Disabled, then moved to another version, then back to the first.
    await folder.sync([Self.listing("notes", sha256: first, enabled: false)], synced: true)
    #expect(!FileManager.default.fileExists(atPath: AppFolder.file(of: "notes", in: directory).path(percentEncoded: false)))
    await folder.sync([Self.listing("notes", sha256: second)], synced: true)
    await folder.sync([Self.listing("notes", sha256: first)], synced: true)
    await folder.sync([Self.listing("notes", sha256: second)], synced: true)

    #expect(await server.downloads == [first, second])
    #expect(try Data(contentsOf: AppFolder.file(of: "notes", in: directory)) == Data("notes 2".utf8))
  }

  @Test("listings arriving together download each hash once")
  func concurrentSyncsDownloadOnce() async throws {
    let server = Server()
    let hash = await server.offer(Data(repeating: 7, count: 1 << 16))
    let (folder, directory) = Self.folder(server)
    defer { remove(directory) }

    await withTaskGroup(of: Void.self) { group in
      for _ in 0..<8 {
        group.addTask { await folder.sync([Self.listing("notes", sha256: hash)], synced: true) }
      }
    }

    #expect(await server.downloads == [hash])
  }

  private func remove(_ directory: URL) {
    do { try FileManager.default.removeItem(at: directory) } catch {
      Issue.record("test folder not removed: \(error)")
    }
  }
}
