import AlightUIOutsiderUI
import SwiftUI

/// The example requests on a plugin's page: frosted cards on a soft
/// blue-to-green gradient, each starting a chat with its text.
struct PluginPromptCard: View {
  let plugin: Plugin
  let start: (String) -> Void

  var body: some View {
    VStack(spacing: 14) {
      ForEach(plugin.prompts, id: \.self) { prompt in
        HStack(alignment: .center, spacing: 16) {
            Text("\(Text("@\(plugin.name) ").fontWeight(.semibold))\(prompt)")
              .font(.system(size: 16))
              .foregroundStyle(Color(white: 0.1))
              .multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right")
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(.black)
              .frame(width: 30, height: 30)
              .alightSurface(.tinted(.white), in: Circle())
          }
          .padding(.horizontal, 15)
          .padding(.vertical, 14)
          .alightSurface(.tinted(.white.opacity(0.55)), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
          .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
              .strokeBorder(.white.opacity(0.7), lineWidth: 1)
          }
          .appsTapTarget("@\(plugin.name) \(prompt)") { start("@\(plugin.name) \(prompt)") }
      }
    }
    .padding(19)
    .alightSurface {
      LinearGradient(
        colors: [
          Color(red: 0.78, green: 0.88, blue: 0.97),
          Color(red: 0.52, green: 0.76, blue: 0.9),
          Color(red: 0.55, green: 0.75, blue: 0.6),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
  }
}
