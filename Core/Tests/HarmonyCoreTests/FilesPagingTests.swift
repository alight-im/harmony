import Foundation
import HarmonyCore
import KwiftDB
import Testing

/// `harmony-files` with a limit answers the newest files a page at a time,
/// of one kind and matching a search across every file, holds only the page
/// on the replica, and shows a send's attachment before the server answers.
@Suite("Files paging")
struct FilesPagingTests {
  static let at: Int64 = 1_763_000_000_000

  /// 130 files, one created per millisecond; every third a picture, and
  /// the oldest named "invoice".
  static func seed(_ harness: SyncHarness) async throws {
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      for index in 0..<130 {
        let picture = index % 3 == 0
        try await rows.save(FileRecord(
          owner: "ada", file: String(format: "file-%03d", index),
          filename: index == 0 ? "Invoice March.pdf" : (picture ? "photo-\(index).jpg" : "notes-\(index).txt"),
          mimeType: picture && index != 0 ? "image/jpeg" : (index == 0 ? "application/pdf" : "text/plain"),
          size: 10, created: Self.at + Int64(index)))
      }
    }
  }

  static func page(_ value: Value?) throws -> FilesPage {
    try ValueDecoder().decode(FilesPage.self, from: try #require(value))
  }

  static func arguments(_ query: FilesQuery) throws -> Value { try ValueEncoder().encode(query) }

  @Test("private draft receipts never consume a page or appear in file results")
  func hiddenPreviewDrafts() async throws {
    let harness = try await SyncHarness()
    try await harness.server.change { run in
      let rows = HarmonyRows(run)
      try await rows.save(FileRecord(
        owner: "ada", file: "sent", filename: "image.jpg", mimeType: "image/jpeg", size: 1, created: Self.at))
      for state: FileRecord.PreviewState in [.uploading, .pending, .interrupted, .discarded] {
        try await rows.save(FileRecord(
          owner: "ada", file: state.rawValue, filename: "receipt", mimeType: "application/octet-stream",
          size: 0, created: Self.at + 1, source: state.rawValue))
      }
    }
    let replica = try await harness.replica("ada")
    let (pageID, _) = try await harness.subscribe(replica, .files, try Self.arguments(FilesQuery(limit: 1)))
    let page = try Self.page(await replica.value(of: pageID))
    #expect(page.files.map(\.file) == ["sent"])
    #expect(!page.more)
    let (allID, _) = try await harness.subscribe(replica, .files, .null)
    let all = try ValueDecoder().decode([FileRecord].self, from: try #require(await replica.value(of: allID)))
    #expect(all.map(\.file) == ["sent"])
    await harness.close()
  }

  @Test("pages grow newest first until every file shows", .timeLimit(.minutes(1)))
  func pagesGrow() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let replica = try await harness.replica("ada")
    var shown: [String] = []
    for limit in [60, 120, 180] {
      let (query, _) = try await harness.subscribe(replica, .files, try Self.arguments(FilesQuery(limit: limit)))
      let page = try Self.page(await replica.value(of: query))
      #expect(page.files.count == min(limit, 130))
      #expect(page.more == (limit < 130))
      #expect(page.files.map(\.created) == page.files.map(\.created).sorted(by: >), "newest first")
      #expect(Array(page.files.map(\.file).prefix(shown.count)) == shown, "a longer page starts with the shorter one")
      shown = page.files.map(\.file)
    }
    #expect(shown.first == "file-129")
    #expect(shown.last == "file-000")
    await harness.close()
  }

  @Test("a kind and a search reach files beyond the first page", .timeLimit(.minutes(1)))
  func kindAndSearch() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let replica = try await harness.replica("ada")

    let (pictures, _) = try await harness.subscribe(
      replica, .files, try Self.arguments(FilesQuery(limit: 10, kind: .images)))
    let picturePage = try Self.page(await replica.value(of: pictures))
    #expect(picturePage.files.count == 10)
    #expect(picturePage.files.allSatisfy { $0.mimeType.hasPrefix("image/") })
    #expect(picturePage.more)

    // The oldest file, far past the first page; typed in another case,
    // without its accentless word order, with one typo.
    let (search, _) = try await harness.subscribe(
      replica, .files, try Self.arguments(FilesQuery(limit: 10, kind: .documents, search: "march invoise")))
    let found = try Self.page(await replica.value(of: search))
    #expect(found.files.map(\.file) == ["file-000"])
    #expect(found.more == false)

    let (none, _) = try await harness.subscribe(
      replica, .files, try Self.arguments(FilesQuery(limit: 10, kind: .images, search: "invoice")))
    #expect(try Self.page(await replica.value(of: none)).files.isEmpty)
    await harness.close()
  }

  @Test("a page holds its own rows on the replica, not every file", .timeLimit(.minutes(1)))
  func pageHoldsItsRows() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let replica = try await harness.replica("ada")
    _ = try await harness.subscribe(replica, .files, try Self.arguments(FilesQuery(limit: 10)))
    // Every file the replica has, computed locally before the server answers.
    let everything = try await replica.subscribe(name: HarmonyQueryName.files.rawValue, arguments: .null)
    let held = try ValueDecoder().decode([FileRecord].self, from: try #require(await replica.value(of: everything)))
    #expect(held.count >= 10)
    #expect(held.count < 130, "the replica got \(held.count) of 130 files for a page of 10")
    await harness.close()
  }

  @Test("a send's attachment shows on the first page before the server answers", .timeLimit(.minutes(1)))
  func pendingAttachmentShows() async throws {
    let harness = try await SyncHarness()
    try await Self.seed(harness)
    let replica = try await harness.replica("ada")
    let (query, _) = try await harness.subscribe(replica, .files, try Self.arguments(FilesQuery(limit: 5)))
    let key = try FileKey.file(owner: "ada", file: "new-photo").text
    let photo = AttachmentRecord(
      attachment: "new-photo", kind: .image, filename: "cat.jpg", mimeType: "image/jpeg", size: 42, location: key)
    _ = try await replica.mutate(
      name: HarmonyMutationName.send.rawValue,
      arguments: try ValueEncoder().encode(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(title: "Hello"),
          message: "m1", parent: nil, text: "", attachments: [photo], at: Self.at + 1_000)))
    let pending = try Self.page(await replica.value(of: query))
    #expect(pending.files.first?.file == "new-photo", "the unsent file leads the page")
    #expect(pending.files.count == 5)

    _ = try await harness.sync(replica)
    let answered = try Self.page(await replica.value(of: query))
    #expect(answered.files.first?.file == "new-photo")
    await harness.close()
  }
}
