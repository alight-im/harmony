#if os(macOS) || os(Linux)
import Foundation

/// An `hsr.call` answer too big for the buffer the module offered, kept for
/// one run until the module collects it with
/// ``HSRHostResponse/collectPendingRequest`` (PLUGIN_ARCHITECTURE.md, HSR and
/// Work): the module learns the size from the first answer's `pending`, makes
/// a buffer that size and calls again, and the work is not done twice.
///
/// It is not `Sendable`: a run's host calls all happen on that run's thread,
/// one at a time.
final class HSRPendingAnswer {
  /// The kept answer, or nil when none waits.
  var data: Data?
}
#endif
