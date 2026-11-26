import HarmonyCore

/// What the migration's traversal of a V1 store hands its results to.
///
/// The importer's sink writes them to the V2 database and file store; the
/// verifier's sink compares them with what is already there. Both see exactly
/// the same records, because both come from the same traversal.
protocol MigrationSink: Sendable {
  /// One record of a V2 table.
  func accept<Record: HarmonyRecord & Equatable>(_ record: Record) async throws

  /// One attachment blob and the file store key it belongs under.
  func accept(blob: BlobSource, key: FileKey) async throws
}
