import SwiftUI

/// A capsule in the compact row that morphs into the editor's rounded surface.
struct ComposerOutline: InsettableShape {
  var expansion: CGFloat
  private var insetAmount: CGFloat = 0

  init(expansion: CGFloat) {
    self.expansion = expansion
  }

  var animatableData: CGFloat {
    get { expansion }
    set { expansion = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
    let capsuleRadius = max(0, min(bounds.width, bounds.height) / 2)
    let editorRadius = min(capsuleRadius, max(0, 24 - insetAmount))
    let radius = capsuleRadius + (editorRadius - capsuleRadius) * expansion
    return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: bounds)
  }

  func inset(by amount: CGFloat) -> Self {
    var shape = self
    shape.insetAmount += amount
    return shape
  }
}
