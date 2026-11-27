import Foundation

/// What a running tunnel call's live output gained between two reads
/// (docs/DATA.md, Background jobs; docs/BASH_MODE.md).
///
/// The row keeps only the live output's last
/// ``HarmonyCore/TunnelCallRecord/liveOutputLimit`` characters, so once the
/// output outgrows that window its start moves on between reads. The new
/// part is then found after the last occurrence of the end already shown.
enum TunnelLiveOutput {
  /// How many of the shown characters locate the new part once the window moved.
  static let anchorLength = 256
  /// Stands for output that came and left the window between two reads.
  static let skipped = "\n[… output not shown …]\n"

  /// The text `live` adds to `shown`, the live output read before it. Empty
  /// when nothing was added.
  static func added(from shown: String, to live: String) -> String {
    if live.hasPrefix(shown) { return String(live.dropFirst(shown.count)) }
    let anchor = String(shown.suffix(anchorLength))
    if !anchor.isEmpty, let found = live.range(of: anchor, options: .backwards) {
      return String(live[found.upperBound...])
    }
    return skipped + live
  }
}
