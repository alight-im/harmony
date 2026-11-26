import HarmonyPluginWire
import SwiftUI

/// A native control for a control node: the host owns the live value and sends what the person entered.
struct WasmControlView: View {
  let control: PluginControl
  let node: PluginNode
  let host: WasmAppHost

  var body: some View {
    switch control {
    case .toggle(let isOn, let tint):
      Toggle(isOn: Binding(get: { isOn }, set: { set(.bool($0)) })) {}
        .labelsHidden()
        .tint(tint?.swiftUI)
    case .slider(let fraction):
      WasmSlider(fraction: fraction) { set(.number($0)) }
    case .stepper:
      Color.clear.frame(width: 0, height: 0)
    case .progress(let fraction):
      if let fraction { ProgressView(value: fraction) } else { ProgressView() }
    case .textField(let text, let prompt, let isSecure):
      WasmTextField(text: text, prompt: prompt, isSecure: isSecure) { set(.string($0)) }
    case .richText(let text, let prompt, let editor, let size, let weight):
      WasmRichTextEditor(
        markdown: text, prompt: prompt, editor: editor, size: size, weight: weight, host: host
      ) { set(.string($0)) }
    }
  }

  /// A value goes to the control's write handle, or a tap when it has none.
  private func set(_ value: PluginValue) {
    if let write = node.handle(.write) {
      host.write(write, value)
    } else if let tap = node.handle(.tap) {
      host.fire(tap)
    }
  }
}
