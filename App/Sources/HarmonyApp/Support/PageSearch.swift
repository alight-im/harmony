import SwiftUI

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
      modifier(PageSearch(text: text, prompt: prompt))
    #else
      self.searchable(text: text, prompt: prompt)
    #endif
  }
}

#if os(iOS)
  private struct PageSearch: ViewModifier {
    @Environment(\.popMoreDestination) private var popMore
    @Binding var text: String
    let prompt: String

    func body(content: Content) -> some View {
      if popMore != nil {
        content.searchable(text: $text, prompt: prompt)
          .toolbar(.visible, for: .bottomBar)
          .toolbar { DefaultToolbarItem(kind: .search, placement: .bottomBar) }
      } else {
        // UIKit owns placement above an existing tab bar.
        content.searchable(text: $text, prompt: prompt)
      }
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
