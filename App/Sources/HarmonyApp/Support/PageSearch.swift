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
    self.searchable(text: text, prompt: prompt)
      #if os(iOS)
        .toolbar { DefaultToolbarItem(kind: .search, placement: .bottomBar) }
      #endif
  }
}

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
