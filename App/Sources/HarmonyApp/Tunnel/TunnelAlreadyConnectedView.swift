import SwiftUI

/// Shown instead of the code or scanner when the computer that showed the code
/// was already set up, so pairing it again changed nothing.
struct TunnelAlreadyConnectedView: View {
  let name: String
  var done: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: "checkmark.circle.fill")
        .font(.system(size: 64))
        .symbolRenderingMode(.palette)
        .foregroundStyle(.white, .green)
      Text("\(name) is already connected")
        .font(.title3.weight(.semibold))
        .multilineTextAlignment(.center)
      Text("It's set up for Work, so there's nothing else to do.")
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
      Button(action: done) {
        Text("Done").frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .padding(.top, 6)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 12)
  }
}
