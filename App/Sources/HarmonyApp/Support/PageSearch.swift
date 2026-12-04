import SwiftUI
import AlightUIOutsiderUI

extension View {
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
      // A bottom toolbar competes with the floating tab bar for the same
      // space. Reserve the field in the page's actual safe area instead.
      self.safeAreaInset(edge: .bottom, spacing: 0) {
        PageSearchField(text: text, prompt: prompt)
          .padding(.horizontal, 22)
          .padding(.bottom, DockedComposerMetrics.tabBarSpacing)
      }
    #else
      self.searchable(text: text, prompt: prompt)
    #endif
  }
}

#if os(iOS)
  private struct PageSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var focused: Bool

    var body: some View {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").accessibilityHidden(true)
        TextField(prompt, text: $text)
          .focused($focused)
          .submitLabel(.search)
          .autocorrectionDisabled()
          .textInputAutocapitalization(.never)
          .onSubmit { focused = false }
        if !text.isEmpty {
          Button { text = "" } label: {
            Image(systemName: "xmark.circle.fill")
              .foregroundStyle(.secondary)
              .frame(width: 44, height: 44)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Clear search")
        }
      }
      .padding(.leading, 14)
      .padding(.trailing, text.isEmpty ? 14 : 2)
      .frame(minHeight: 46)
      .glassEffect(.regular, in: .capsule)
      .contentShape(Capsule())
      .onTapGesture { focused = true }
    }
  }
#endif

struct EmptyPageSymbol: View {
  let label: String
  let systemImage: String

  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: systemImage).font(.largeTitle).accessibilityHidden(true)
      Text(label).font(.subheadline).multilineTextAlignment(.center)
    }
    .foregroundStyle(.secondary)
    .padding(.horizontal)
  }
}
