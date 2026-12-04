import SwiftUI
import Testing

@testable import HarmonyApp

@Suite struct ComposerOutlineTests {
  @Test(arguments: [CGFloat(48), CGFloat(72)])
  func compactOutlineHasNativeCapsuleEndsAtDifferentHeights(height: CGFloat) {
    let bounds = CGRect(x: 0, y: 0, width: 340, height: height)
    let outline = ComposerOutline(expansion: 0).path(in: bounds)
    let capsule = Capsule(style: .continuous).path(in: bounds)

    for x in stride(from: CGFloat(3), to: height / 2, by: 4) {
      for y in stride(from: CGFloat(3), to: height / 2, by: 4) {
        let point = CGPoint(x: x, y: y)
        #expect(outline.contains(point) == capsule.contains(point))
      }
    }
  }
}
