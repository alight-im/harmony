import AlightUIOutsiderUI
import SwiftUI
import Security
import UniformTypeIdentifiers

/// Which Harmony server this device dials. Applying restarts the connection.
struct ServerSettingsView: View {
  @Environment(DeviceSettings.self) private var settings
  @State private var draft = ServerDraft(host: "", port: "", trustRoots: "")
  @State private var loaded = false
  @State private var importingCA = false
  @State private var importError: String?

  var body: some View {
    AlightSettingsPage {
      AlightSettingsSection(
        "Server",
        footer: importError
          ?? "Apps and server sync over QUIC. Leave trusted roots empty for a server with a publicly issued certificate."
      ) {
        field("Host", systemImage: "network", text: $draft.host)
        field("Port", systemImage: "number", text: $draft.port)
        if Platform.isMac {
          field("Trusted roots (PEM file)", systemImage: "checkmark.shield", text: $draft.trustRoots)
        } else {
          Button {
            importingCA = true
          } label: {
            Label(draft.trustRoots.isEmpty ? "Import trusted CA" : "Replace trusted CA", systemImage: "checkmark.shield")
          }
          if !draft.trustRoots.isEmpty {
            LabeledContent("Trusted roots", value: "Private CA")
            Button("Use system roots instead") { draft.trustRoots = "" }
          }
        }
      }
    }
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Apply", systemImage: "checkmark", role: .confirm) {
          guard let endpoint = draft.endpoint else { return }
          settings.serverHost = endpoint.host
          settings.serverPort = endpoint.port
          settings.serverTrustRoots = endpoint.trustRoots ?? ""
        }
        .disabled(draft.endpoint == nil || draft == stored)
      }
    }
    .navigationTitle("Server")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .fileImporter(isPresented: $importingCA, allowedContentTypes: [.item]) { result in
        switch result {
        case .success(let url):
          do {
            draft.trustRoots = try importTrustedCA(from: url)
            importError = nil
          } catch {
            importError = "Could not import CA: \(error.localizedDescription)"
          }
        case .failure(let error):
          importError = "Could not open certificate: \(error.localizedDescription)"
        }
      }
    #endif
    .onAppear {
      guard !loaded else { return }
      loaded = true
      draft = stored
    }
  }

  #if os(iOS)
  /// File-provider URLs may be temporary and unavailable to the QUIC stack.
  /// Copy a validated PEM into the app sandbox and store that durable path.
  private func importTrustedCA(from url: URL) throws -> String {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let data = try Data(contentsOf: url)
    guard let pem = String(data: data, encoding: .utf8),
      let start = pem.range(of: "-----BEGIN CERTIFICATE-----"),
      let end = pem.range(of: "-----END CERTIFICATE-----", range: start.upperBound..<pem.endIndex),
      let der = Data(base64Encoded: String(pem[start.upperBound..<end.lowerBound]).filter { !$0.isWhitespace }),
      SecCertificateCreateWithData(nil, der as CFData) != nil
    else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let directory = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    ).appending(path: "Harmony", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let target = directory.appending(path: "trusted-ca-\(UUID().uuidString).pem")
    try data.write(to: target, options: .atomic)
    return target.path
  }
  #endif

  private var stored: ServerDraft {
    ServerDraft(host: settings.serverHost, port: String(settings.serverPort), trustRoots: settings.serverTrustRoots)
  }

  private func field(_ title: String, systemImage: String, text: Binding<String>) -> some View {
    AlightSettingsRow(title, systemImage: systemImage) {
      TextField(title, text: text)
        .labelsHidden()
        .multilineTextAlignment(.trailing)
        .autocorrectionDisabled()
        #if os(iOS)
          .textInputAutocapitalization(.never)
        #endif
    }
  }
}
