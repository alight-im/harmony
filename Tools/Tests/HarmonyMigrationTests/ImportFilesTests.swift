import Foundation
import HarmonyCore
import Testing

@testable import HarmonyMigration

@Suite("Import: files and the report")
struct ImportFilesTests {
  private let owner = V1Fixture.owner

  private func bytes(_ store: LocalFileStore, _ key: FileKey) async throws -> Data {
    var data = Data()
    for try await chunk in try await store.get(key) { data.append(chunk) }
    return data
  }

  @Test func fileRowsAndBytesAreStored() async throws {
    try await ImportedWorld.with { world in
      let store = try world.files
      try await world.rows { rows in
        let uploaded = try #require(try await rows.find(FileRecord.Key(owner: owner, file: V1Fixture.uploaded)))
        #expect(uploaded.filename == "photo.png" && uploaded.mimeType == "image/png" && uploaded.created == 30)
        #expect(uploaded.conversation == V1Fixture.stuck && uploaded.message == "stuck-u1")
        #expect(uploaded.location == "files/\(owner)/\(V1Fixture.uploaded)" && uploaded.source == nil)
        let library = try #require(try await rows.find(FileRecord.Key(owner: owner, file: V1Fixture.libraryText)))
        #expect(library.conversation == nil && library.message == nil && library.source == "chatgpt")
        let ghost = try #require(try await rows.find(FileRecord.Key(owner: owner, file: V1Fixture.bytesMissing)))
        #expect(ghost.location == nil)
        let derived = try #require(try await rows.find(FileRecord.Key(owner: owner, file: V1Fixture.derived)))
        #expect(derived.conversation == V1Fixture.stuck && derived.message == "stuck-u1" && derived.created == 41)
        #expect(derived.location != nil)
        let lost = try #require(try await rows.find(FileRecord.Key(owner: owner, file: V1Fixture.attachmentMissing)))
        #expect(lost.location == nil)
        #expect(try await rows.count(.files) == 5)
      }
      #expect(try await bytes(store, FileKey("files/\(owner)/\(V1Fixture.uploaded)")) == V1Fixture.uploadedBytes)
      #expect(try await bytes(store, FileKey("files/\(owner)/\(V1Fixture.derived)")) == V1Fixture.derivedBytes)
      #expect(try await bytes(store, FileKey("files/\(owner)/\(V1Fixture.libraryText)")) == V1Fixture.libraryBytes)
      #expect(try await store.exists(FileKey("files/\(owner)/\(V1Fixture.orphanBlob)")) == false)
      #expect(world.summary.counts["blobs"] == 3)
      #expect(world.summary.counts["files.derived-from-attachments"] == 2)
    }
  }

  @Test func everythingSkippedIsReported() async throws {
    try await ImportedWorld.with { world in
      let counts = world.summary.counts
      #expect(counts["skipped.damaged-lines"] == 4)
      #expect(counts["skipped.torn-tails"] == 1)
      #expect(counts["skipped.orphan-threads"] == 1)
      #expect(counts["skipped.orphan-blobs"] == 1)
      #expect(counts["skipped.partial-blobs"] == 1)
      #expect(counts["skipped.work-folders"] == 1)
      #expect(counts["skipped.settings"] == 5)
      let skipped = world.summary.issues.filter { $0.severity == .skipped }.map(\.location)
      #expect(skipped.contains("\(owner)/settings/artifact.a1"))
      #expect(skipped.contains("\(owner)/settings/usage.nobody"))
      #expect(skipped.contains("\(owner)/settings/route.title.\(V1Fixture.retired)"))
      #expect(skipped.contains("store/conversations.kten:8"))
      #expect(skipped.contains("store/files/\(V1Fixture.orphanBlob)"))
      #expect(!world.summary.isClean)
      // The trash is never read.
      #expect(!skipped.contains { $0.contains("trash") })
    }
  }

  @Test func rowCountsAreAsExpected() async throws {
    try await ImportedWorld.with { world in
      let counts = world.summary.counts
      #expect(counts["stores"] == 2)
      #expect(counts["projects"] == 1)
      #expect(counts["pages"] == 2)
      #expect(counts["conversations"] == 5)
      #expect(counts["messages"] == 16)
      #expect(counts["memories"] == 2)
      #expect(counts["files"] == 5)
      #expect(counts["preferences"] == 2)
      #expect(counts["accounts"] == 2)
    }
  }
}
