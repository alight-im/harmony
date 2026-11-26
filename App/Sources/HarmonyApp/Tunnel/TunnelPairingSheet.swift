import SwiftUI

/// Sets up a computer for Work. On the Mac: use this Mac, or show a code for
/// the phone. On the phone: scan or type the code a Mac shows.
///
/// Stub: the tunnel is not decided (docs/DATA.md), so the controls that would
/// pair are disabled and the sheet says so.
struct TunnelPairingSheet: View {
  @Environment(\.dismiss) private var dismiss
  @State private var tunnel = TunnelModel()
  /// The computer's name once a code turns out to be for one already set up.
  @State private var alreadyConnected: String?

  var body: some View {
    ZStack {
      if let alreadyConnected {
        TunnelAlreadyConnectedView(name: alreadyConnected) { dismiss() }
          .padding(24)
          .frame(maxWidth: 460)
          .transition(.opacity)
      } else {
        pairing.transition(.opacity)
      }
    }
    .animation(.easeInOut(duration: 0.35), value: alreadyConnected)
  }

  private var pairing: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 20) {
          Image(systemName: "desktopcomputer")
            .font(.system(size: 44))
            .foregroundStyle(.secondary)
            .padding(.top, 12)
          Text("Run Work on your computer")
            .font(.title2.weight(.semibold))
          Text(
            "Work chats stay on the server, but their files and commands can run on your Mac through a tunnel."
          )
          .font(.callout)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
          content
          if let error = tunnel.errorMessage {
            Text(error)
              .font(.footnote)
              .foregroundStyle(.red)
          }
        }
        .padding(24)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity)
      }
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Not now") { dismiss() }
        }
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    #if os(macOS) || targetEnvironment(macCatalyst)
      TunnelMacPairingView()
    #else
      TunnelPhonePairingView(tunnel: tunnel)
    #endif
  }
}

#if os(macOS) || targetEnvironment(macCatalyst)
  /// The Mac's choices: use this Mac, or show a code for the phone.
  struct TunnelMacPairingView: View {
    var body: some View {
      VStack(spacing: 16) {
        Button {
        } label: {
          Text("Use this Mac").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(true)
        Button {
        } label: {
          Text("Pair with a QR code").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .disabled(true)
      }
    }
  }
#else
  /// The phone's choices: scan the code a Mac shows, or type it.
  struct TunnelPhonePairingView: View {
    let tunnel: TunnelModel
    @State private var code = ""

    var body: some View {
      VStack(spacing: 16) {
        Text("On your Mac, open HarmonyAI, then Settings, then Tunnel, and pick Pair with a QR code.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
        if TunnelQRScanner.isAvailable {
          TunnelQRScanner(
            found: { _ in tunnel.errorMessage = TunnelModel.unavailable },
            failed: { tunnel.errorMessage = "The camera could not start scanning: \($0)" })
          .frame(height: 260)
          .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        HStack {
          TextField("Pairing code", text: $code)
            .keyboardType(.numberPad)
            .textContentType(.oneTimeCode)
            .font(.system(.title3, design: .monospaced))
            .textFieldStyle(.roundedBorder)
          Button("Pair") {}
            .buttonStyle(.borderedProminent)
            .disabled(true)
        }
      }
    }
  }
#endif
