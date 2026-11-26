import SwiftUI

struct SafeAreaReader<Content: View>: View {
  let content: (EdgeInsets) -> Content

  var body: some View {
    GeometryReader { proxy in
      content(proxy.safeAreaInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}
