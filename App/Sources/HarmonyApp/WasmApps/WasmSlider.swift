import SwiftUI

/// A slider whose value lives here while dragging; the app hears the value when the drag ends.
struct WasmSlider: View {
  let fraction: Double
  let write: (Double) -> Void
  @State private var value = 0.0

  var body: some View {
    Slider(value: $value) { editing in if !editing { write(value) } }
      .onAppear { value = fraction }
      .onChange(of: fraction) { _, new in value = new }
  }
}
