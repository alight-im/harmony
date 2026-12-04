import AlightUIOutsiderUI
import SwiftUI
import Logging

#if os(iOS)
  import WebKit
#endif

/// Full-screen artifact viewer: a live Preview (HTML/SVG/Markdown) or the raw
/// Code, plus a menu to switch modes, copy, and save/share. Presented as a
/// `fullScreenCover` from the chat and Library.
struct ArtifactViewerView: View {
  let artifact: ArtifactView
  @Environment(\.dismiss) private var dismiss
  @State private var mode: Mode

  enum Mode: Hashable { case preview, code }

  init(artifact: ArtifactView) {
    self.artifact = artifact
    _mode = State(initialValue: artifact.type.hasLivePreview ? .preview : .code)
  }

  var body: some View {
    NavigationStack {
      Group {
        if mode == .preview && artifact.type.hasLivePreview {
          preview
        } else {
          codeView
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .alightSurface(.page)
      .navigationTitle(artifact.title)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "xmark")
          }
          .accessibilityLabel("Close")
        }
        ToolbarItem(placement: .primaryAction) {
          menu
        }
      }
    }
  }

  private var menu: some View {
    Menu {
      if artifact.type.hasLivePreview {
        Picker("View", selection: $mode) {
          Label("Preview", systemImage: "eye").tag(Mode.preview)
          Label("Code", systemImage: "chevron.left.forwardslash.chevron.right")
            .tag(Mode.code)
        }
        Divider()
      }
      Button {
        MessageClipboard.copy(artifact.content)
      } label: {
        Label("Copy", systemImage: "doc.on.doc")
      }
      if let file = exportFile {
        ShareLink(item: file) {
          Label("Save…", systemImage: "square.and.arrow.up")
        }
      } else {
        ShareLink(item: artifact.content) {
          Label("Save…", systemImage: "square.and.arrow.up")
        }
      }
    } label: {
      Image(systemName: "ellipsis")
    }
    .accessibilityLabel("Artifact actions")
  }

  @ViewBuilder
  private var preview: some View {
    switch artifact.type {
    case .markdown:
      ScrollView {
        MarkdownTextView(text: artifact.content)
          .font(.body)
          .padding(20)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    case .html, .svg:
      #if os(iOS)
        ArtifactWebView(html: htmlDocument)
          .ignoresSafeArea(.container, edges: .bottom)
      #else
        codeView
      #endif
    default:
      codeView
    }
  }

  private var codeView: some View {
    ScrollView([.vertical, .horizontal]) {
      Text(artifact.content)
        .font(.system(.footnote, design: .monospaced))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
    .alightSurface(.page)
  }

  /// For SVG, wrap the raw markup in a minimal centered HTML page; HTML is used
  /// as-is.
  private var htmlDocument: String {
    if artifact.type == .svg {
      return
        "<!doctype html><html><head><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"></head><body style=\"margin:0;display:grid;place-items:center;min-height:100vh;background:#fff\">\(artifact.content)</body></html>"
    }
    return artifact.content
  }

  /// A temp file URL so ShareLink offers "Save to Files" with the right
  /// extension. Nil if writing fails (falls back to sharing the raw text).
  private var exportFile: URL? {
    let name =
      (artifact.identifier.isEmpty ? "artifact" : artifact.identifier)
      + "." + artifact.type.fileExtension(language: artifact.language)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
      try artifact.content.data(using: .utf8)?.write(to: url)
      return url
    } catch {
      Logger(label: "harmony.artifacts")
        .warning("artifact not written for sharing; its text is shared instead", metadata: ["error": "\(error)"])
      return nil
    }
  }
}

#if os(iOS)
  /// A sandboxed WKWebView that renders an artifact's HTML. `baseURL: nil` loads
  /// it as an `about:blank` document with no access to app origins.
  private struct ArtifactWebView: UIViewRepresentable {
    let html: String

    func makeUIView(context: Context) -> WKWebView {
      let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
      webView.isOpaque = false
      webView.backgroundColor = .white
      webView.scrollView.backgroundColor = .white
      return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
      if context.coordinator.lastHTML != html {
        context.coordinator.lastHTML = html
        webView.loadHTMLString(html, baseURL: nil)
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
      var lastHTML: String?
    }
  }
#endif
