import HarmonyCore

/// Writes what the walk finds into the V2 database and file store.
///
/// Writing is idempotent: a row replaces the row with the same key, and a blob
/// already stored under its key with the same size is left as it is.
struct ImportSink: MigrationSink {
  let rows: TargetRows
  let files: any FileStore
  let report: MigrationReport

  func accept<Record: HarmonyRecord & Equatable>(_ record: Record) async throws {
    try await rows.save(record)
  }

  func accept(blob: BlobSource, key: FileKey) async throws {
    if let stored = try await files.metadata(of: key), stored.size == blob.size {
      await report.count("blobs.already-stored")
      return
    }
    let stored = try await files.put(SourceFileChunks(url: blob.url), forKey: key)
    if stored.size != blob.size {
      await report.count("warnings.blob-size-changed")
      await report.issue(.warning, blob.label, "the file changed while it was copied (listed \(blob.size) bytes, copied \(stored.size)); re-run to copy it again")
    }
  }
}
