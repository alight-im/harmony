import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyWorker

/// harmonyd serves App packages by hash from its own disk, fetching each
/// from the file store once (PLUGIN_ARCHITECTURE.md, Every device holds only
/// its installed Apps).
@Suite("App packages")
struct AppPackageTests {
  /// A file store in memory that counts the objects read from it.
  actor MemoryStore: FileStore {
    private var objects: [String: Data] = [:]
    private(set) var reads = 0

    nonisolated func put<Chunks: AsyncSequence>(_ chunks: Chunks, forKey key: FileKey) async throws -> FileMetadata
    where Chunks.Element == Data, Chunks.Failure == any Error {
      var data = Data()
      for try await chunk in chunks { data.append(chunk) }
      await store(data, at: key.text)
      return FileMetadata(size: Int64(data.count))
    }

    func store(_ data: Data, at key: String) { objects[key] = data }

    func get(_ key: FileKey) async throws -> AsyncThrowingStream<Data, any Error> {
      guard let data = objects[key.text] else { throw FileStoreError.notFound(key) }
      reads += 1
      // Two chunks, as a network body arrives.
      let half = data.count / 2
      return AsyncThrowingStream { continuation in
        continuation.yield(data.prefix(half))
        continuation.yield(data.dropFirst(half))
        continuation.finish()
      }
    }

    func metadata(of key: FileKey) async throws -> FileMetadata? {
      objects[key.text].map { FileMetadata(size: Int64($0.count)) }
    }

    func delete(_ key: FileKey) async throws { objects[key.text] = nil }
  }

  private static func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "app-packages-\(UUID().uuidString)", directoryHint: .isDirectory)
  }

  private static func read(_ package: AppPackageCache.Package) throws -> Data {
    defer {
      do { try package.handle.close() } catch { Issue.record("package not closed: \(error)") }
    }
    return try package.handle.readToEnd() ?? Data()
  }

  @Test("harmonyd fetches a hash from the file store once")
  func fetchesOnce() async throws {
    let bytes = Data((0..<200_000).map { UInt8($0 % 251) })
    let hash = AppPackageHash.of(bytes)
    let key = try FileKey(AppPublication.fileKey(app: "notes", sha256: hash))
    let store = MemoryStore()
    await store.store(bytes, at: key.text)
    let directory = Self.temporaryDirectory()
    defer { remove(directory) }
    let cache = AppPackageCache(directory: directory, store: store, limit: 1 << 30)

    // Many devices at once, then later ones.
    let served = try await withThrowingTaskGroup(of: Data.self) { group in
      for _ in 0..<12 { group.addTask { try Self.read(try await cache.package(sha256: hash, key: key)) } }
      return try await group.reduce(into: [Data]()) { $0.append($1) }
    }
    let later = try Self.read(try await cache.package(sha256: hash, key: key))
    // harmonyd restarted keeps what it fetched.
    let restarted = AppPackageCache(directory: directory, store: store, limit: 1 << 30)
    let afterRestart = try Self.read(try await restarted.package(sha256: hash, key: key))

    #expect(served.allSatisfy { $0 == bytes })
    #expect(later == bytes && afterRestart == bytes)
    #expect(await store.reads == 1)
  }

  @Test("a stored object holding other bytes is refused, and not fetched again")
  func otherBytesRefused() async throws {
    let store = MemoryStore()
    let expected = AppPackageHash.of(Data("published".utf8))
    let key = try FileKey("apps/notes/26.12.3.hsr")
    // A version patched in place before packages were named by hash.
    await store.store(Data("patched".utf8), at: key.text)
    let directory = Self.temporaryDirectory()
    defer { remove(directory) }
    let cache = AppPackageCache(directory: directory, store: store, limit: 1 << 30)

    for _ in 0..<3 {
      await #expect(throws: AppPackageCacheError.otherBytes(expected: expected, found: AppPackageHash.of(Data("patched".utf8)))) {
        _ = try await cache.package(sha256: expected, key: key)
      }
    }
    #expect(await store.reads == 1)
  }

  @Test("a republished package gets a new hash and URL; the old hash stops answering")
  func republishedPackageGetsNewHash() async throws {
    let harness = try await SyncHarness()
    let server = await harness.server
    try await server.change { run in
      try await HarmonyRows(run).save(PublisherRecord(publisher: "studio", name: "Studio", members: ["author"], updated: 1))
    }
    let store = MemoryStore()
    let directory = Self.temporaryDirectory()
    defer { remove(directory) }
    let packages = AppPackages(
      database: await harness.database, cache: AppPackageCache(directory: directory, store: store, limit: 1 << 30))

    /// Publishes `bytes` as version 26.12.3 of `notes`, as `harmony app publish` does.
    func publish(_ bytes: Data, at: Int64) async throws -> AppPublication {
      let hash = AppPackageHash.of(bytes)
      let publication = AppPublication(
        app: "notes", version: "26.12.3", size: Int64(bytes.count), sha256: hash,
        details: AppDetails(
          name: "Notes", summary: "", description: "", publisher: "studio", icon: nil, hasUI: false, hasPlugin: true,
          hasHelper: false, functions: []),
        sections: [], builtIn: true, publisher: "studio", publishedBy: "author",
        file: AppPublication.fileKey(app: "notes", sha256: hash))
      await store.store(bytes, at: publication.fileKey)
      _ = try await server.call(
        .appCatalogPublish, AppCatalogPublication(apps: [publication], owner: "person", at: at),
        answer: AppCatalogAnswer.self)
      return publication
    }

    let first = try await publish(Data("notes, first build".utf8), at: 10)
    #expect(try Self.read(try await packages.package(owner: "person", app: "notes", sha256: first.sha256))
      == Data("notes, first build".utf8))

    // The same version again with other bytes.
    let second = try await publish(Data("notes, patched build".utf8), at: 20)
    let row = try #require(try await harness.find(AppVersionRecord.Key(owner: "person", app: "notes", version: "26.12.3")))

    #expect(second.sha256 != first.sha256)
    #expect(second.fileKey != first.fileKey)
    #expect(row.sha256 == second.sha256 && row.file == second.fileKey)
    #expect(try Self.read(try await packages.package(owner: "person", app: "notes", sha256: second.sha256))
      == Data("notes, patched build".utf8))
    await #expect(throws: AppPackageCacheError.self) {
      _ = try await packages.package(owner: "person", app: "notes", sha256: first.sha256)
    }
    // The first package's object is still the first build's bytes.
    let fresh = Self.temporaryDirectory()
    defer { remove(fresh) }
    #expect(try Self.read(try await AppPackageCache(directory: fresh, store: store, limit: 1 << 30)
      .package(sha256: first.sha256, key: FileKey(first.fileKey))) == Data("notes, first build".utf8))
    await harness.close()
  }

  /// Publishes `bytes` as `version` of `notes`, storing it and its icon
  /// under its hash as `harmony app publish` does.
  private static func publish(
    _ bytes: Data, version: String = "26.12.3", builtIn: Bool, at: Int64, server: SyncServer, store: MemoryStore
  ) async throws -> (AppPublication, AppCatalogAnswer) {
    let hash = AppPackageHash.of(bytes)
    let publication = AppPublication(
      app: "notes", version: version, size: Int64(bytes.count), sha256: hash,
      details: AppDetails(
        name: "Notes", summary: "", description: "", publisher: "studio",
        icon: AppPublication.iconKey(app: "notes", sha256: hash), hasUI: false, hasPlugin: true, hasHelper: false,
        functions: []),
      sections: [], builtIn: builtIn, publisher: "studio", publishedBy: "author",
      file: AppPublication.fileKey(app: "notes", sha256: hash))
    await store.store(bytes, at: publication.fileKey)
    await store.store(Data("icon".utf8), at: AppPublication.iconKey(app: "notes", sha256: hash))
    let answer = try await server.call(
      .appCatalogPublish, AppCatalogPublication(apps: [publication], owner: "person", at: at), answer: AppCatalogAnswer.self)
    return (publication, answer)
  }

  @Test("a superseded package is deleted from the file store and harmonyd's cache")
  func supersededPackageDeleted() async throws {
    let harness = try await SyncHarness()
    let server = await harness.server
    try await server.change { run in
      try await HarmonyRows(run).save(PublisherRecord(publisher: "studio", name: "Studio", members: ["author"], updated: 1))
    }
    let store = MemoryStore()
    let directory = Self.temporaryDirectory()
    defer { remove(directory) }
    let cache = AppPackageCache(directory: directory, store: store, limit: 1 << 30)
    let packages = AppPackages(database: await harness.database, cache: cache)
    let releaser = AppPackageReleaser(store: store, cache: cache)

    let (first, _) = try await Self.publish(Data("notes 1".utf8), builtIn: true, at: 10, server: server, store: store)
    _ = try Self.read(try await packages.package(owner: "person", app: "notes", sha256: first.sha256))
    // A patch of the same version: no row names the first package any more.
    let (second, answer) = try await Self.publish(Data("notes 2".utf8), builtIn: true, at: 20, server: server, store: store)
    await releaser.release(answer.unreferenced)

    #expect(answer.unreferenced.map(\.sha256) == [first.sha256])
    #expect(try await store.metadata(of: FileKey(first.fileKey)) == nil)
    #expect(try await store.metadata(of: FileKey(AppPublication.iconKey(app: "notes", sha256: first.sha256))) == nil)
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "\(first.sha256).hsr").path(percentEncoded: false)))
    #expect(try await store.metadata(of: FileKey(second.fileKey)) != nil)
    await harness.close()
  }

  @Test("a package some row still names is never deleted")
  func referencedPackageKept() async throws {
    let harness = try await SyncHarness()
    let server = await harness.server
    try await server.change { run in
      try await HarmonyRows(run).save(PublisherRecord(publisher: "studio", name: "Studio", members: ["author"], updated: 1))
    }
    let store = MemoryStore()

    // A built-in App's next version: the account keeps the old version's row.
    let (kept, _) = try await Self.publish(Data("notes 1".utf8), builtIn: true, at: 10, server: server, store: store)
    let (_, nextVersion) = try await Self.publish(
      Data("notes 2".utf8), version: "26.12.4", builtIn: true, at: 20, server: server, store: store)
    // A catalog App someone added, then replaced in the catalog: their row still names it.
    try await server.change { run in
      try await HarmonyRows(run).save(AppVersionRecord(
        owner: "other", app: "notes", version: "26.12.4", file: AppPublication.fileKey(app: "notes", sha256: kept.sha256),
        size: 7, sha256: kept.sha256, details: kept.details, uploaded: 25))
    }
    let (_, replaced) = try await Self.publish(
      Data("notes 3".utf8), version: "26.12.5", builtIn: false, at: 30, server: server, store: store)
    let withdrawn = try await server.call(
      .appCatalogPublish, AppCatalogPublication(apps: [], owner: "person", at: 40), answer: AppCatalogAnswer.self)
      .unreferenced
    let directory = Self.temporaryDirectory()
    defer { remove(directory) }
    let releaser = AppPackageReleaser(store: store, cache: AppPackageCache(directory: directory, store: store, limit: 1 << 30))
    await releaser.release(nextVersion.unreferenced + replaced.unreferenced + withdrawn)

    #expect(nextVersion.unreferenced.isEmpty)
    #expect(!replaced.unreferenced.contains { $0.sha256 == kept.sha256 })
    #expect(!withdrawn.contains { $0.sha256 == kept.sha256 })
    #expect(try await store.metadata(of: FileKey(kept.fileKey)) != nil)
    await harness.close()
  }

  private func remove(_ directory: URL) {
    guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return }
    do { try FileManager.default.removeItem(at: directory) } catch {
      Issue.record("test folder not removed: \(error)")
    }
  }
}
