#if os(macOS) || os(Linux)
import Foundation

/// The one lock on a script package's folder, held while SwiftPM builds in
/// it. Every program on the computer that compiles scripts shares that
/// folder and its `main.swift` (the tunnel, its `--prepare-scripts`, the
/// app), so without it one could take the module built for another's script.
///
/// The system releases it when its holder ends, however it ends.
struct HSRScriptPackageLock {
  private let file: FileHandle

  /// Waits until no other compiler builds in `folder`.
  ///
  /// - Throws: ``HSRScriptCompilerError/timedOut`` after `timeoutSeconds`,
  ///   ``HSRScriptCompilerError/packageNotLocked(_:)`` when the system
  ///   refuses the lock, or cancellation.
  init(folder: URL, timeoutSeconds: Int64) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let path = folder.appending(path: "build.lock").path(percentEncoded: false)
    // Made when missing, and never emptied: another program may hold it.
    let descriptor = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
    guard descriptor >= 0 else { throw HSRScriptCompilerError.packageNotLocked(errno) }
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    let deadline = ContinuousClock.now + .seconds(timeoutSeconds)
    while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
      let reason = errno
      guard reason == EWOULDBLOCK || reason == EINTR else { throw HSRScriptCompilerError.packageNotLocked(reason) }
      guard ContinuousClock.now < deadline else { throw HSRScriptCompilerError.timedOut }
      try await Task.sleep(for: .milliseconds(20))
    }
    self.file = file
  }

  /// Lets the next compiler build.
  func release() throws { try file.close() }
}
#endif
