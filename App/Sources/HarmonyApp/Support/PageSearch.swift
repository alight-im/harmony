import SwiftUI
import AlightUIOutsiderUI

extension View {
  /// A main-surface page's search field. iOS's automatic placement docks the
  /// field at the screen's bottom, where the nav bar covers it, so on iOS it
  /// is pinned to the navigation drawer instead. Everywhere else the
  /// placement stays automatic.
  /// The page's search field, reporting whether it is active, so a page can
  /// step out of its way (the Work list hides its composer while searching).
  func harmonyPageSearchable(text: Binding<String>, isPresented: Binding<Bool>, prompt: String) -> some View {
    #if os(iOS)
      self.searchable(
        text: text, isPresented: isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
    #else
      self.searchable(text: text, isPresented: isPresented, prompt: prompt)
    #endif
  }

  func harmonyPageSearchable(text: Binding<String>, prompt: String) -> some View {
    #if os(iOS)
      self.safeAreaInset(edge: .bottom, spacing: 0) { BottomPageSearch(text: text, prompt: prompt) }
    #else
      self.searchable(text: text, prompt: prompt)
    #endif
  }
}

#if os(iOS)
  private struct BottomPageSearch: View {
    @Binding var text: String
    let prompt: String
    @Environment(\.popMoreDestination) private var pop
    @Environment(DockedComposerMetrics.self) private var metrics
    @FocusState private var focused: Bool

    var body: some View {
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(prompt, text: $text)
          .focused($focused)
          .submitLabel(.search)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onSubmit { focused = false }
        if !text.isEmpty || focused {
          Button {
            text = ""
            focused = false
          } label: { Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44) }
          .accessibilityLabel("Clear search")
        }
      }
      .tint(.primary)
      .padding(.leading, 17)
      .padding(.trailing, 6)
      .frame(minHeight: 50)
      .alightSurface(.glass, in: Capsule())
      .padding(.horizontal, 18)
      .padding(.bottom, 10 + (pop == nil && !focused ? metrics.tabBarLift : 0))
    }
  }
#endif

struct EmptyPageSymbol: View {
  let label: String
  let systemImage: String

  var body: some View {
    Image(systemName: systemImage)
      .font(.largeTitle)
      .foregroundStyle(.secondary)
      .accessibilityLabel(label)
  }
}
