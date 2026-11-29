#if os(iOS)
  import HarmonyClient
  import HarmonyCore
  import HarmonyUI
  import SwiftUI
  import UIKit

  /// The sheet a shake opens: a bug or an idea, what the person writes, and
  /// the screenshot taken as they shook, which they can look at or leave
  /// out. A translucent glass sheet over the app it reports on. Debug builds
  /// add a Developer section with what developers need.
  struct FeedbackSheet: View {
    let screenshot: UIImage?
    let context: FeedbackContext
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FeedbackKind.bug
    @State private var text = ""
    @State private var includesScreenshot = true
    @State private var previewing = false
    @State private var sending = false
    @State private var failure: String?
    @FocusState private var writing: Bool

    var body: some View {
      NavigationStack {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            Picker("Kind", selection: $kind) {
              Label("Something's wrong", systemImage: "ladybug").tag(FeedbackKind.bug)
              Label("An idea", systemImage: "lightbulb").tag(FeedbackKind.idea)
            }
            .pickerStyle(.segmented)
            report
            if let failure {
              Label(failure, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
            }
            Text(footnote)
              .font(.footnote)
              .foregroundStyle(.secondary)
            #if DEBUG
              developer
            #endif
          }
          .padding(.horizontal, 20)
          .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(kind == .bug ? "Report a Problem" : "Share an Idea")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", role: .cancel) { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Send", systemImage: "arrow.up", role: .confirm) { Task { await send() } }
              .disabled(!canSend)
          }
        }
      }
      .presentationDetents([.medium, .large])
      .presentationDragIndicator(.visible)
      .presentationContentInteraction(.scrolls)
      .fullScreenCover(isPresented: $previewing) { preview }
      .onAppear { writing = true }
    }

    /// The screenshot beside what the person writes, in one card.
    private var report: some View {
      HStack(alignment: .top, spacing: 14) {
        if let screenshot, includesScreenshot {
          Button { previewing = true } label: {
            Image(uiImage: screenshot)
              .resizable()
              .scaledToFit()
              .frame(height: 148)
              .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
              .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                  .strokeBorder(.white.opacity(0.18), lineWidth: 1)
              }
              .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
          }
          .buttonStyle(.plain)
          .overlay(alignment: .topTrailing) {
            Button {
              withAnimation(.snappy) { includesScreenshot = false }
            } label: {
              Image(systemName: "xmark")
                .font(.caption2.weight(.bold))
                .frame(width: 24, height: 24)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .offset(x: 8, y: -8)
            .accessibilityLabel("Leave out the screenshot")
          }
          .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
        VStack(alignment: .leading, spacing: 10) {
          TextField(prompt, text: $text, axis: .vertical)
            .lineLimit(5...12)
            .focused($writing)
            .font(.body)
          if screenshot != nil, !includesScreenshot {
            Button("Add the screenshot back", systemImage: "photo") {
              withAnimation(.snappy) { includesScreenshot = true }
            }
            .font(.footnote)
            .buttonStyle(.borderless)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(16)
      .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var preview: some View {
      NavigationStack {
        Group {
          if let screenshot {
            Image(uiImage: screenshot).resizable().scaledToFit().padding()
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.harmonySystemBackground)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done", systemImage: "checkmark", role: .confirm) { previewing = false }
          }
        }
      }
    }

    #if DEBUG
      /// What a developer needs, shown and sent from debug builds only.
      private var developer: some View {
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Label("Developer", systemImage: "hammer")
              .font(.headline)
            Spacer()
            Button("Copy", systemImage: "doc.on.doc") {
              UIPasteboard.general.string = context.diagnostics
              toasts.show("Diagnostics copied")
            }
            .font(.footnote)
            .buttonStyle(.glass)
          }
          Text(context.diagnostics ?? "")
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
      }
    #endif

    private var prompt: String {
      kind == .bug ? "What went wrong? What did you expect?" : "What would make Harmony better?"
    }

    private var footnote: String {
      var parts = ["your device model", "the app version"]
      if screenshot != nil, includesScreenshot { parts.insert("the screenshot", at: 0) }
      return "Sent with \(ListFormatter.localizedString(byJoining: parts)), so we can see what you saw."
    }

    private var canSend: Bool {
      !sending && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (screenshot != nil && includesScreenshot))
    }

    private func send() async {
      sending = true
      failure = nil
      defer { sending = false }
      do {
        let report = app.minter.id()
        var location: String?
        if let screenshot, includesScreenshot, let files = app.files, let data = screenshot.jpegData(compressionQuality: 0.8) {
          location = try await files.upload(data, file: app.minter.id())
        }
        try await app.connection.sendFeedback(FeedbackReportSave(
          report: report, kind: kind, text: text, screenshot: location, device: context.device,
          system: context.system, app: context.app, screen: context.screen, conversation: context.conversation,
          diagnostics: context.diagnostics, at: Int64((Date().timeIntervalSince1970 * 1000).rounded())))
        toasts.show(kind == .bug ? "Thanks, your report is on its way" : "Thanks for the idea")
        dismiss()
      } catch {
        failure = "Couldn't send it: \(error.localizedDescription)"
      }
    }
  }

  extension View {
    /// Opens the feedback sheet, with a screenshot of the app, when the
    /// person shakes the device, in every build.
    func shakeToSendFeedback() -> some View {
      modifier(ShakeToSendFeedback())
    }
  }

  private struct ShakeToSendFeedback: ViewModifier {
    @Environment(AppModel.self) private var app
    @State private var shown: Shown?

    struct Shown: Identifiable {
      let id = UUID()
      let screenshot: UIImage?
      let context: FeedbackContext
    }

    func body(content: Content) -> some View {
      content
        .sheet(item: $shown) { shown in
          FeedbackSheet(screenshot: shown.screenshot, context: shown.context)
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { note in
          guard shown == nil else { return }
          // The picture is taken before the sheet shows, so it is of the app.
          let screenshot = (note.object as? UIWindow)?.snapshot()
          shown = Shown(screenshot: screenshot, context: FeedbackContext(app: app))
        }
    }
  }
#endif
