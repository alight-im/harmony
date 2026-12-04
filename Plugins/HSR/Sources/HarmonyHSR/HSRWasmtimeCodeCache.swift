#if os(macOS) || os(Linux)
#if canImport(CWasmtime)
import Crypto
import Foundation

/// Cranelift's machine code for modules this computer has run, on disk under
/// each module's SHA-256 (PLUGIN_ARCHITECTURE.md, Engine).
///
/// A module seen for the first time is queued here; one background job at a
/// time compiles it with Cranelift and writes the build, unless the disk is
/// low. The folder is kept under ``maximumBytes``, least recently used
/// first. The folder's name carries Wasmtime's version, and Wasmtime itself
/// refuses a build made by another version or configuration, which is then
/// dropped and made again.
actor HSRWasmtimeCodeCache {
  /// Where the builds live, one `<sha256>.cwasm` file each.
  nonisolated let directory: URL
  /// Modules waiting for Cranelift, oldest first.
  private var pending: [(key: String, bytes: Data, compile: @Sendable (Data) throws -> Data)] = []
  /// Whether a background job is draining ``pending``.
  private var optimizing = false
  /// The module the background job is compiling now.
  private var compiling: String?

  /// The most the folder holds: a script's Cranelift build is about 98 MB,
  /// so four of them.
  static let maximumBytes: Int64 = 400 * 1024 * 1024
  /// No build is written while the disk has less than this free after it.
  static let minimumFreeBytes: Int64 = 2 * 1024 * 1024 * 1024
  /// The most modules waiting at once; older ones are dropped first. Each
  /// holds its 27 MB binary.
  static let maximumPending = 4

  init(directory: URL) {
    self.directory = directory
  }

  /// The cache key of a module's binary: its SHA-256, in hex.
  nonisolated static func key(for bytes: Data) -> String {
    var hash = SHA256()
    // Raw bytes, so the key does not depend on which Foundation `Data` comes from.
    bytes.withUnsafeBytes { hash.update(bufferPointer: $0) }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }

  /// The build of the module with `key`, when there is one.
  nonisolated func file(for key: String) -> URL? {
    let file = location(of: key)
    return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
  }

  /// Marks the build of `key` as just used, so it is the last to go.
  nonisolated func markUsed(_ key: String) {
    do {
      try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: location(of: key).path(percentEncoded: false))
    } catch {
      Self.report("could not mark the Wasmtime build \(key) as used: \(error)")
    }
  }

  /// Drops the build of `key`, which Wasmtime could not load, and says why
  /// in the log.
  nonisolated func discard(_ key: String, because failure: any Error) {
    Self.report("dropping the Wasmtime build \(key), which could not be loaded: \(failure)")
    do {
      try FileManager.default.removeItem(at: location(of: key))
    } catch {
      Self.report("could not remove the Wasmtime build \(key): \(error)")
    }
  }

  /// Queues the module `bytes` with `key` for Cranelift; `compile` answers
  /// its serialized build. Returns at once.
  nonisolated func optimizeLater(
    _ bytes: Data, key: String, compile: @escaping @Sendable (Data) throws -> Data
  ) {
    // Not awaited: the caller's run must not wait for the background
    // compile, which reports its own failures to the log.
    Task(priority: .background) { await self.enqueue(bytes, key: key, compile: compile) }
  }

  /// Adds a module to ``pending`` and starts the background job when none
  /// runs.
  private func enqueue(_ bytes: Data, key: String, compile: @escaping @Sendable (Data) throws -> Data) {
    guard file(for: key) == nil, compiling != key, !pending.contains(where: { $0.key == key }) else { return }
    pending.append((key, bytes, compile))
    if pending.count > Self.maximumPending { pending.removeFirst(pending.count - Self.maximumPending) }
    guard !optimizing else { return }
    optimizing = true
    Task.detached(priority: .background) { await self.drain() }
  }

  /// Compiles and stores the pending modules one at a time.
  private func drain() async {
    while !pending.isEmpty {
      let next = pending.removeFirst()
      compiling = next.key
      await Self.build(next.bytes, key: next.key, into: location(of: next.key), compile: next.compile)
      compiling = nil
      prune()
    }
    optimizing = false
  }

  /// Compiles one module with Cranelift, off the actor, and writes its
  /// build when the disk has room. Failures go to the log: the module keeps
  /// running on Winch's build.
  @concurrent
  private static func build(
    _ bytes: Data, key: String, into file: URL, compile: @Sendable (Data) throws -> Data
  ) async {
    do {
      let started = ContinuousClock.now
      let build = try compile(bytes)
      guard try hasRoom(for: build.count, in: file.deletingLastPathComponent()) else {
        report("not keeping the Cranelift build of \(key): the disk is low")
        return
      }
      try build.write(to: file, options: .atomic)
      report("kept the Cranelift build of \(key) (\(build.count) bytes, compiled in \(ContinuousClock.now - started))")
    } catch {
      report("could not keep a Cranelift build of \(key): \(error)")
    }
  }

  /// Whether writing `count` bytes in `folder` leaves ``minimumFreeBytes``
  /// free; creates the folder.
  private static func hasRoom(for count: Int, in folder: URL) throws -> Bool {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let free = try folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
    return Int64(free) - Int64(count) >= minimumFreeBytes
  }

  /// Removes the least recently used builds beyond ``maximumBytes``.
  private func prune() {
    do {
      let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
      let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        .filter { $0.pathExtension == "cwasm" }
        .map { file in (file, try file.resourceValues(forKeys: Set(keys))) }
        .sorted { ($0.1.contentModificationDate ?? .distantPast) > ($1.1.contentModificationDate ?? .distantPast) }
      var total: Int64 = 0
      for (file, values) in files {
        total += Int64(values.fileSize ?? 0)
        if total > Self.maximumBytes { try FileManager.default.removeItem(at: file) }
      }
    } catch {
      Self.report("could not prune the Wasmtime build cache at \(directory.path(percentEncoded: false)): \(error)")
    }
  }

  /// Where the build of `key` lives.
  private nonisolated func location(of key: String) -> URL {
    directory.appending(path: "\(key).cwasm", directoryHint: .notDirectory)
  }

  /// Writes one line to the process's log (standard error, which the tunnel
  /// sends to its log file).
  private nonisolated static func report(_ message: String) {
    FileHandle.standardError.write(Data("hsr wasmtime: \(message)\n".utf8))
  }
}
#endif
#endif
