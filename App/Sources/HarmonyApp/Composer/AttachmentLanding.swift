#if canImport(KCoreGraphics)
import KCoreGraphics
#else
import CoreGraphics
#endif
import Observation

/// Where each composer thumbnail sits on screen, so a photo taken or picked
/// in the add menu can morph into its slot. A thumbnail stays hidden while a
/// photo is on its way to it.
@MainActor
@Observable
final class AttachmentLanding {
  static let shared = AttachmentLanding()

  var frames: [String: CGRect] = [:]
  var incoming: Set<String> = []
}
