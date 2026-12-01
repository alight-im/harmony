import SwiftUI

extension View {
  /// A main-surface page's search field. iOS's automatic placement docks the
  /// field at the screen's bottom, where the nav bar covers it, so on iOS it
  /// is pinned to the navigation drawer instead. Everywhere else the
  /// placement stays automatic.
  func harmonyPageSearchable(text: Binding<String>, prompt: String) -> some View {
    #if os(iOS)
      self.searchable(
        text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
    #else
      self.searchable(text: text, prompt: prompt)
    #endif
  }
}
