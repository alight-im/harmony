import SwiftUI

/// The sign-in screen's text field: a centered capsule.
struct SignInFieldStyle: ViewModifier {
  func body(content: Content) -> some View {
    content
      .textFieldStyle(.plain)
      .font(.body)
      .padding(.horizontal, 18)
      .frame(minHeight: 54)
      .multilineTextAlignment(.center)
      .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
  }
}

/// The sign-in screen's filled button.
struct SignInFilledStyle: ViewModifier {
  let enabled: Bool

  func body(content: Content) -> some View {
    content
      .font(.body.weight(.semibold))
      .frame(maxWidth: .infinity, minHeight: 54)
      .foregroundStyle(.white)
      .background(Capsule().fill(Color.black.opacity(enabled ? 1 : 0.3)))
      .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
      .contentShape(Capsule())
  }
}
