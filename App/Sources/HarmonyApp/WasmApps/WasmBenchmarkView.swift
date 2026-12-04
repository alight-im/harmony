import SwiftUI
import WebKit

/// Measures the path a Wasm app's updates take: message round trips for
/// realistic patch sizes, and whether WebKit throttles the hidden page's
/// timers, with the web view outside every window or inside one.
struct WasmBenchmarkView: View {
  let host: WasmAppHost
  @State private var rows: [Row] = []
  @State private var isRunning = false
  @State private var inWindow = false
  @Environment(\.dismiss) private var dismiss

  struct Row: Identifiable {
    let id = UUID()
    let label: String
    let value: String
  }

  /// Payload sizes: a tap, a small patch, a screenful, a large list.
  private static let sizes = [64, 1024, 16 * 1024, 256 * 1024]
  private static let rounds = 100

  var body: some View {
    NavigationStack {
      List {
        Section {
          Toggle("Web view in the window", isOn: $inWindow)
          Button(isRunning ? "Running…" : "Run") { Task { await run() } }
            .disabled(isRunning)
        } footer: {
          Text("The web view runs with inactiveSchedulingPolicy = .none. Round trips go host → page → Wasm → page → host.")
        }
        Section("Device") {
          LabeledContent("Thermal state", value: Self.thermal)
          LabeledContent("Low Power Mode", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")
        }
        if !rows.isEmpty {
          Section("Results") {
            ForEach(rows) { LabeledContent($0.label, value: $0.value) }
          }
        }
      }
      .navigationTitle("Benchmark")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .overlay {
        // Keeps the hidden web view in a window so its scripts run; it draws
        // nothing visible and takes no touches.
        if inWindow { WebViewAnchor(webView: host.webView).allowsHitTesting(false).accessibilityHidden(true) }
      }
    }
  }

  private func run() async {
    isRunning = true
    rows = []
    for size in Self.sizes {
      var samples: [Double] = []
      for _ in 0..<Self.rounds {
        samples.append(Self.milliseconds(await host.ping(payload: 64, replyBytes: size)))
      }
      samples.sort()
      let median = samples[samples.count / 2]
      let p95 = samples[samples.count * 95 / 100]
      let throughput = Double(size) / (median / 1000) / 1_048_576
      rows.append(Row(label: "Reply \(Self.bytes(size))", value: String(format: "p50 %.2f ms · p95 %.2f ms · %.1f MB/s", median, p95, throughput)))
    }
    let burst = await Self.burst(host, count: 200)
    rows.append(Row(label: "200 in flight", value: String(format: "%.0f msg/s", 200 / Self.seconds(burst))))
    do {
      let rate = try await host.timerRate(milliseconds: 2000)
      rows.append(Row(label: "1 ms timers", value: String(format: "%.0f per second", rate)))
    } catch {
      rows.append(Row(label: "1 ms timers", value: "failed: \(explain(error))"))
    }
    isRunning = false
  }

  /// Sends `count` pings at once and returns how long until every pong arrived.
  private static func burst(_ host: WasmAppHost, count: Int) async -> Duration {
    let clock = ContinuousClock()
    let begin = clock.now
    await withDiscardingTaskGroup { group in
      for _ in 0..<count {
        group.addTask { _ = await host.ping(payload: 64, replyBytes: 64) }
      }
    }
    return clock.now - begin
  }

  private static func milliseconds(_ duration: Duration) -> Double { seconds(duration) * 1000 }

  private static func seconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
  }

  private static func bytes(_ count: Int) -> String {
    count >= 1024 ? "\(count / 1024) KB" : "\(count) B"
  }

  private static var thermal: String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal: "Nominal"
    case .fair: "Fair"
    case .serious: "Serious"
    case .critical: "Critical"
    @unknown default: "Unknown"
    }
  }
}
