import CoreGraphics

/// What a UIKit pan reports to the shell.
struct SidebarOpenPanValue {
  var translation: CGSize
  var predictedEndTranslation: CGSize
  var velocity: CGSize
  var cancelled = false
}
