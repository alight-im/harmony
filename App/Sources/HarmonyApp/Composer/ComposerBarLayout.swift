import SwiftUI

/// Lays out the composer's field and buttons in one of two shapes, keeping
/// the same subviews in both so switching animates and never rebuilds the
/// field (which would drop the keyboard).
///
/// - Resting: one row — the plus, the field inline, then the trailing
///   buttons. The model chip sits hidden under the field.
/// - Composing: the field across the full width on top, and under it the
///   row — the plus, the model chip, then the trailing buttons.
///
/// Either way the row is the last thing in the bar, ``ComposerBar/rowHeight``
/// tall, so its middle stays ``ComposerBar/rowCenterFromBottom`` above the
/// bar's bottom edge, where the sidebar lines up its buttons.
///
/// Subviews, in order: the field, the plus, the model chip, the trailing
/// buttons.
struct ComposerBarLayout: Layout {
  var isComposing: Bool
  /// The row's height: ``ComposerBar/rowHeight``, passed in by the bar.
  var rowHeight: CGFloat

  private enum Part: Int {
    case field, add, model, trailing
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard subviews.count == 4 else { return .zero }
    let width = proposal.width ?? 320
    let field = fieldSize(width: width, subviews: subviews)
    let height = isComposing ? field.height + rowHeight : max(rowHeight, field.height)
    return CGSize(width: width, height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    guard subviews.count == 4 else { return }
    let field = fieldSize(width: bounds.width, subviews: subviews)
    let rowTop = bounds.maxY - rowHeight
    let add = subviews[Part.add.rawValue].sizeThatFits(.unspecified)
    let trailing = subviews[Part.trailing.rawValue].sizeThatFits(.unspecified)
    // Long model names must leave room for the context and send controls.
    let available = max(0, bounds.width - add.width - trailing.width)
    let model = subviews[Part.model.rawValue].sizeThatFits(
      ProposedViewSize(width: available, height: rowHeight))

    subviews[Part.add.rawValue].place(
      at: CGPoint(x: bounds.minX, y: rowTop + (rowHeight - add.height) / 2), proposal: ProposedViewSize(add))
    subviews[Part.trailing.rawValue].place(
      at: CGPoint(x: bounds.maxX - trailing.width, y: rowTop + (rowHeight - trailing.height) / 2),
      proposal: ProposedViewSize(trailing))
    subviews[Part.model.rawValue].place(
      at: CGPoint(x: bounds.minX + add.width, y: rowTop + (rowHeight - model.height) / 2),
      proposal: ProposedViewSize(model))

    if isComposing {
      subviews[Part.field.rawValue].place(
        at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: ProposedViewSize(field))
    } else {
      // Inline in the row, between the plus and the trailing buttons.
      let y = rowTop + (rowHeight - field.height) / 2
      subviews[Part.field.rawValue].place(at: CGPoint(x: bounds.minX + add.width, y: y), proposal: ProposedViewSize(field))
    }
  }

  /// The field's size: the bar's full width while composing, else the room
  /// the row leaves between the plus and the trailing buttons.
  private func fieldSize(width: CGFloat, subviews: Subviews) -> CGSize {
    let fieldWidth: CGFloat
    if isComposing {
      fieldWidth = width
    } else {
      let add = subviews[Part.add.rawValue].sizeThatFits(.unspecified).width
      let trailing = subviews[Part.trailing.rawValue].sizeThatFits(.unspecified).width
      fieldWidth = max(width - add - trailing, 1)
    }
    let height = subviews[Part.field.rawValue].sizeThatFits(ProposedViewSize(width: fieldWidth, height: nil)).height
    return CGSize(width: fieldWidth, height: height)
  }
}
