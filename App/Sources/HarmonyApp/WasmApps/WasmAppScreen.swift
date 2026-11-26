import HSRAppPackage
import HarmonyClient
import HarmonyPluginWire
import SwiftUI

/// An App's UI, shown full page from its downloaded `.hsr` (``AppDownloads``):
/// the native rebuild of its tree, and the transport benchmark behind the
/// toolbar's gauge.
struct WasmAppScreen: View {
  let appID: String
  let name: String
  @State private var host: WasmAppHost?
  @State private var loadFailure: String?
  @State private var showsBenchmark = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(AppModel.self) private var model

  private var download: AppDownloads.State? { model.apps.downloads.states[appID] }

  var body: some View {
    GeometryReader { proxy in
      Group {
        if let host {
          content(host)
            .onAppear { host.start(environment(proxy.size)) }
            .onChange(of: colorScheme) { host.update(environment(proxy.size)) }
            .onChange(of: proxy.size) { _, size in host.update(environment(size)) }
        } else if let loadFailure {
          ContentUnavailableView(
            "\(name) couldn't open", systemImage: "exclamationmark.triangle", description: Text(loadFailure))
        } else {
          switch download {
          case .failed(let reason):
            ContentUnavailableView("\(name) isn't installed", systemImage: "arrow.down.circle", description: Text(reason))
          case .downloading, nil:
            ProgressView("\(name) is still being installed on this device.")
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          case .ready:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
          }
        }
      }
    }
    .navigationTitle(name)
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button("Benchmark", systemImage: "gauge.with.dots.needle.67percent") { showsBenchmark = true }
          .disabled(host?.status != .running)
      }
    }
    .sheet(isPresented: $showsBenchmark) {
      if let host { WasmBenchmarkView(host: host) }
    }
    .task(id: download) {
      guard host == nil, case .ready = download else { return }
      do {
        let package = try await AppDownloads.package(of: appID)
        guard let app = WasmApp(package) else {
          loadFailure = "\(name) \(package.version) has no UI for this device."
          return
        }
        loadFailure = nil
        let created = WasmAppHost(app: app, connection: model.connection)
        let mention = name
        created.onAsk = { [model] _ in
          // ALIGHT.md, Ask AI: back to Harmony's home with a new chat mentioning the App.
          model.startNewConversation(draft: "@\(mention) ")
        }
        host = created
        await created.run()
      } catch is CancellationError {
        return
      } catch {
        loadFailure = "\(error)"
      }
    }
  }

  @ViewBuilder
  private func content(_ host: WasmAppHost) -> some View {
    switch host.status {
    case .loading:
      ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
    case .failed(let reason):
      ContentUnavailableView("\(name) stopped", systemImage: "exclamationmark.triangle", description: Text(reason))
    case .running:
      if let tree = host.tree {
        WasmNodeView(node: tree, host: host)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .safeAreaInset(edge: .bottom, spacing: 0) { keyboardAccessories(tree, host: host) }
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }

  /// The App's keyboard toolbar while one of its editors has the keyboard,
  /// and its keyboard replacement while it shows one (ALIGHT.md, Editing).
  @ViewBuilder
  private func keyboardAccessories(_ tree: PluginNode, host: WasmAppHost) -> some View {
    let replacement = tree.first { $0.kind == .keyboardReplacement }
    let toolbar = tree.first { $0.kind == .keyboardToolbar }
    VStack(spacing: 8) {
      if let toolbar, host.focusedEditor != nil || replacement != nil {
        ForEach(toolbar.children, id: \.key) { WasmNodeView(node: $0, host: host) }
          .padding(.horizontal, 12)
      }
      if let replacement {
        ForEach(replacement.children, id: \.key) { WasmNodeView(node: $0, host: host) }
          .transition(.move(edge: .bottom).combined(with: .opacity))
      }
    }
    .animation(.smooth, value: replacement?.key)
  }

  private func environment(_ size: CGSize) -> PluginEnvironment {
    PluginEnvironment(appID: appID, isDark: colorScheme == .dark, width: size.width, height: size.height)
  }
}
