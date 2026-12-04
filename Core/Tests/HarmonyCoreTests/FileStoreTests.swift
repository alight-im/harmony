import Foundation
import HarmonyCore
import Testing

@Suite("File store")
struct FileStoreTests {
  private struct Boom: Error {}

  /// Chunks that fail after the first one.
  private struct FailingChunks: AsyncSequence {
    typealias Element = Data
    typealias Failure = any Error
    func makeAsyncIterator() -> Iterator { Iterator() }
    struct Iterator: AsyncIteratorProtocol {
      var sent = false
      mutating func next() async throws -> Data? {
        if sent { throw Boom() }
        sent = true
        return Data("partial".utf8)
      }
    }
  }

  private func withStore<T>(_ body: (LocalFileStore, URL) async throws -> T) async throws -> T {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmony-files-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer {
      do {
        try FileManager.default.removeItem(at: root)
      } catch {
        Issue.record("could not remove \(root.path): \(error)")
      }
    }
    return try await body(try LocalFileStore(root: root), root)
  }

  private func chunks(_ parts: [String]) -> AsyncThrowingStream<Data, any Error> {
    AsyncThrowingStream { continuation in
      for part in parts { continuation.yield(Data(part.utf8)) }
      continuation.finish()
    }
  }

  private func read(_ stream: AsyncThrowingStream<Data, any Error>) async throws -> Data {
    var data = Data()
    for try await chunk in stream { data.append(chunk) }
    return data
  }

  @Test func storesAndReadsBackChunks() async throws {
    try await withStore { store, _ in
      let key = try FileKey("files/user_1/abc")
      let metadata = try await store.put(chunks(["hello ", "world"]), forKey: key)
      #expect(metadata == FileMetadata(size: 11))
      #expect(try await store.exists(key))
      #expect(try await store.metadata(of: key) == FileMetadata(size: 11))
      #expect(try await read(try await store.get(key)) == Data("hello world".utf8))
    }
  }

  @Test func readsLargeObjectsInSeveralChunks() async throws {
    try await withStore { store, _ in
      let key = try FileKey("big")
      let bytes = Data((0..<1_000_000).map { UInt8($0 % 253) })
      let source = AsyncThrowingStream<Data, any Error> { continuation in
        continuation.yield(bytes)
        continuation.finish()
      }
      try await store.put(source, forKey: key)
      var count = 0
      var total = Data()
      for try await chunk in try await store.get(key) {
        count += 1
        total.append(chunk)
      }
      #expect(count > 1)
      #expect(total == bytes)
    }
  }

  @Test func putReplacesAnExistingObject() async throws {
    try await withStore { store, _ in
      let key = try FileKey("a/b")
      try await store.put(chunks(["one"]), forKey: key)
      try await store.put(chunks(["second"]), forKey: key)
      #expect(try await read(try await store.get(key)) == Data("second".utf8))
    }
  }

  @Test func aFailedPutLeavesNothingAndKeepsTheOldObject() async throws {
    try await withStore { store, root in
      let key = try FileKey("a/b")
      await #expect(throws: Boom.self) { try await store.put(FailingChunks(), forKey: key) }
      #expect(try await store.exists(key) == false)
      try await store.put(chunks(["kept"]), forKey: key)
      await #expect(throws: Boom.self) { try await store.put(FailingChunks(), forKey: key) }
      #expect(try await read(try await store.get(key)) == Data("kept".utf8))
      let leftovers = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: ".incoming").path)
      #expect(leftovers.isEmpty)
    }
  }

  @Test func deleteRemovesAndIgnoresMissingObjects() async throws {
    try await withStore { store, _ in
      let key = try FileKey("x")
      try await store.put(chunks(["data"]), forKey: key)
      try await store.delete(key)
      #expect(try await store.exists(key) == false)
      try await store.delete(key)
      await #expect(throws: FileStoreError.notFound(key)) { _ = try await store.get(key) }
      #expect(try await store.metadata(of: key) == nil)
    }
  }

  @Test func aDirectoryIsNotAnObject() async throws {
    try await withStore { store, _ in
      try await store.put(chunks(["data"]), forKey: FileKey("dir/leaf"))
      #expect(try await store.exists(FileKey("dir")) == false)
    }
  }

  @Test func keysAreChecked() throws {
    #expect(throws: FileKey.Invalid.empty) { try FileKey("") }
    #expect(throws: FileKey.Invalid.badSegment("..")) { try FileKey("a/../b") }
    #expect(throws: FileKey.Invalid.badSegment(".hidden")) { try FileKey(".hidden") }
    #expect(throws: FileKey.Invalid.badSegment("")) { try FileKey("a//b") }
    #expect(throws: FileKey.Invalid.badSegment("a b")) { try FileKey("a b") }
    #expect(throws: FileKey.Invalid.tooLong) { try FileKey(String(repeating: "a/", count: 300)) }
    #expect(try FileKey("files/user_2x/6f1c-aa.bin").segments == ["files", "user_2x", "6f1c-aa.bin"])
  }

  @Test func fileKeysEscapeTheOwner() throws {
    #expect(try FileKey.file(owner: "user_2abc", file: "f1").text == "files/user_2abc/f1")
    #expect(try FileKey.file(owner: "a b/é=", file: "f1").text == "files/a=20b=2F=C3=A9=3D/f1")
    #expect(throws: FileKey.Invalid.badSegment("")) { try FileKey.file(owner: "", file: "f") }
  }
}
