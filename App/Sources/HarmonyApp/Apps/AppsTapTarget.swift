import SwiftUI

extension View {
  /// Makes the whole view a tap target that a swipe never triggers.
  ///
  /// A `Button` still fires on touch-up after the finger has moved a long way
  /// when nothing else took the gesture, so a short diagonal swipe through a
  /// list opened rows by accident. A tap gesture fails as soon as the finger
  /// moves (about 10 points). VoiceOver still reads it as a button.
  func appsTapTarget(_ label: String, action: @escaping () -> Void) -> some View {
    contentShape(Rectangle())
      .onTapGesture(perform: action)
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(label)
      .accessibilityAction(.default, action)
  }
}
