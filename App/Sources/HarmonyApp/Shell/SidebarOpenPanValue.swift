#if canImport(KCoreGraphics)
import KCoreGraphics
#else
import CoreGraphics
#endif

/// What a UIKit pan reports to the shell.
struct SidebarOpenPanValue {
  var translation: CGSize
  var cancelled = false
  var predictedEndTranslation: CGSize
}
