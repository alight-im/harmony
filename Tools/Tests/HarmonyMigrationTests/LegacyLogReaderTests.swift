import Foundation
import Testing

@testable import HarmonyMigration

@Suite("V1 log files")
struct LegacyLogReaderTests {
  private func events(_ contents: Data) async throws -> [LegacyLogEvent] {
    try await withTemporaryDirectory { directory in
      let url = directory.appending(path: "log.kten")
      try contents.write(to: url)
      var found: [LegacyLogEvent] = []
      for try await event in LegacyLogReader(url: url) { found.append(event) }
      return found
    }
  }

  @Test func readsRecordsAndSkipsWhatV1Skips() async throws {
    let text =
      LegacyText.line(#"A { n: 1 }"#) + "\n" + "00000000 A { n: 2 }\n" + "short\n" + "ZZZZZZZZ A { n: 3 }\n"
      + LegacyText.line("A { n: ") + LegacyText.line(#"A { n: 4 }"#) + "0000"
    let found = try await events(Data(text.utf8))
    #expect(found.count == 7)
    guard found.count == 7 else { return }
    #expect(found[0] == .record(.object(tag: "A", fields: [LegacyField(name: "n", value: .int(1))]), line: 1, lossy: false))
    #expect(found[1] == .damaged(line: 3, reason: "checksum does not match"))
    #expect(found[2] == .damaged(line: 4, reason: "no checksum prefix"))
    #expect(found[3] == .damaged(line: 5, reason: "no checksum prefix"))
    #expect(found[4] == .damaged(line: 6, reason: "value text does not parse"))
    #expect(found[5] == .record(.object(tag: "A", fields: [LegacyField(name: "n", value: .int(4))]), line: 7, lossy: false))
    #expect(found[6] == .tornTail(line: 8, bytes: 4))
  }

  @Test func upperCaseChecksumDigitsAreDamagedLikeV1() async throws {
    let found = try await events(Data("ABCDEF12 A { }\n".utf8))
    #expect(found == [.damaged(line: 1, reason: "no checksum prefix")])
  }

  @Test func readsLargeLinesAcrossChunks() async throws {
    let big = String(repeating: "x", count: 3_000_000)
    let text = LegacyText.line(LegacyText.object("Big", ["text": LegacyText.quote(big)])) + LegacyText.line("B { }")
    let found = try await events(Data(text.utf8))
    #expect(found.count == 2)
    if case .record(let value, _, _) = found[0] { #expect(value.text("text").count == 3_000_000) }
  }

  @Test func neverChangesTheFile() async throws {
    try await withTemporaryDirectory { directory in
      let url = directory.appending(path: "log.kten")
      let original = Data((LegacyText.line("A { }") + "torn").utf8)
      try original.write(to: url)
      for try await _ in LegacyLogReader(url: url) {}
      #expect(try Data(contentsOf: url) == original)
    }
  }

  @Test func reportsDamageThroughTheLogFile() async throws {
    try await withTemporaryDirectory { directory in
      let url = directory.appending(path: "log.kten")
      try Data((LegacyText.line("A { }") + "junk\n" + "torn").utf8).write(to: url)
      let report = MigrationReport()
      var seen = 0
      try await LegacyLogFile.forEachRecord(at: url, label: "store/log.kten", report: report) { _ in seen += 1 }
      let summary = await report.summary()
      #expect(seen == 1)
      #expect(summary.counts["skipped.damaged-lines"] == 1)
      #expect(summary.counts["skipped.torn-tails"] == 1)
      #expect(summary.issues.map(\.location) == ["store/log.kten:2", "store/log.kten:3"])
      try await LegacyLogFile.forEachRecord(at: directory.appending(path: "absent.kten"), label: "x", report: report) { _ in seen += 1 }
      #expect(seen == 1)
    }
  }
}
