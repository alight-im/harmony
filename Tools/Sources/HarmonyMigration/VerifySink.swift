import Foundation
import HarmonyCore

/// Compares what the walk finds with what the V2 database and file store already hold.
///
/// Every record is looked up by key and compared in full; every blob must be stored with the
/// source's size, and the bytes of every `deepEvery`-th blob (chosen by a stable hash of its key)
/// are compared too.
struct VerifySink: MigrationSink {
  let rows: TargetRows
  let files: any FileStore
  let report: MigrationReport
  /// Compare the bytes of one blob in this many (1 compares them all).
  let deepEvery: Int

  func accept<Record: HarmonyRecord & Equatable>(_ record: Record) async throws {
    let table = Record.table.name
    guard let stored = try await rows.find(record.key) else {
      await report.mismatch("\(table) \(record.key.values)", "row is missing from the V2 database")
      return
    }
    guard stored == record else {
      await report.mismatch("\(table) \(record.key.values)", "row differs in: \(RecordDifference.fields(stored, record).joined(separator: ", "))")
      return
    }
    await report.count("verified.\(table)")
  }

  func accept(blob: BlobSource, key: FileKey) async throws {
    guard let stored = try await files.metadata(of: key) else {
      await report.mismatch(key.text, "blob is missing from the file store")
      return
    }
    guard stored.size == blob.size else {
      await report.mismatch(key.text, "blob is \(stored.size) bytes in the file store, \(blob.size) in the source")
      return
    }
    await report.count("verified.blobs")
    guard Self.stableHash(key.text) % UInt64(max(deepEvery, 1)) == 0 else { return }
    if try await BlobComparison.isEqual(try await files.get(key), toFileAt: blob.url) {
      await report.count("verified.blob-bytes-compared")
    } else {
      await report.mismatch(key.text, "blob bytes differ from the source")
    }
  }

  private static func stableHash(_ text: String) -> UInt64 {
    text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
  }
}
