import KwiftUI

/// The sample Harmony app: state, a button, a toggle, a text field and a
/// keyed list, enough to show every path between the plugin and the host.
struct SampleView: View {
  @State private var count = 0
  @State private var isOn = false
  @State private var name = ""
  @State private var items = ["Alight", "Charts", "Notes"]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("Hello from Wasm")
          .font(.largeTitle)
          .bold()
        Text(name.isEmpty ? "Type your name below." : "Hi, \(name)!")
          .foregroundStyle(.secondary)
        HStack(spacing: 12) {
          Button("Count: \(count)") {
            withAnimation(.spring()) { count += 1 }
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color.blue.opacity(0.15), in: Capsule())
          Spacer()
        }
        Toggle("Show the list", isOn: $isOn)
        TextField("Name", text: $name)
        if isOn {
          VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
              Text(item)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            Button("Add") { items.append("Item \(items.count + 1)") }
          }
        }
      }
      .padding(20)
    }
  }
}
