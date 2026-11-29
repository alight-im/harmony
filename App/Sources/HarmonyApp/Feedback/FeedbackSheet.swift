#if os(iOS)
  import HarmonyClient
  import HarmonyCore
  import HarmonyUI
  import PhotosUI
  import SwiftUI
  import UIKit

  /// The sheet a shake opens: a bug or an idea, what the person writes, and
  /// the screenshot taken as they shook, which they can look at or leave
  /// out. A translucent glass sheet over the app it reports on. Internal
  /// (debug) builds add a severity menu for problems and let a developer
  /// send an image from the photo library instead of the screenshot.
  struct FeedbackSheet: View {
    let screenshot: UIImage?
    let context: FeedbackContext
    @Environment(AppModel.self) private var app
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FeedbackKind.bug
    @State private var text = ""
    /// How bad a problem is, chosen in internal builds.
    @State private var severity = FeedbackSeverity.moderate
    @State private var includesScreenshot = true
    /// The picture shown whole in the shared viewer.
    @State private var viewed: ViewedImage?
    @Namespace private var zoom
    /// An image a developer picked from the photo library in an internal
    /// build, sent instead of the screenshot.
    @State private var libraryImage: UIImage?
    @State private var libraryItem: PhotosPickerItem?
    @State private var sending = false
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
            #if DEBUG
              if kind == .bug { severityMenu }
            #endif
            Text(footnote)
              .font(.footnote)
              .foregroundStyle(.secondary)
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
      // Detents and grabber are set where UIKit presents it
      // (FeedbackPresenter).
      .imageViewer($viewed, in: zoom)
      .task(id: libraryItem) { await loadLibraryImage() }
      .onAppear { writing = true }
    }

    /// The screenshot beside what the person writes, in one card.
    private var report: some View {
      HStack(alignment: .top, spacing: 14) {
        if let screenshot = picture, includesScreenshot {
          Button {
            if let cgImage = screenshot.cgImage {
              viewed = ViewedImage(id: "feedback-screenshot", content: .picture(cgImage), filename: "Screenshot")
            }
          } label: {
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
          .imageViewerSource("feedback-screenshot", in: zoom)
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
          if picture != nil, !includesScreenshot {
            Button("Add the screenshot back", systemImage: "photo") {
              withAnimation(.snappy) { includesScreenshot = true }
            }
            .font(.footnote)
            .buttonStyle(.borderless)
          }
          #if DEBUG
            // Developers only: report on an image from the library.
            PhotosPicker(selection: $libraryItem, matching: .images) {
              Label(libraryImage == nil ? "Use an Image from Photos" : "Choose Another Image", systemImage: "photo.on.rectangle")
            }
            .font(.footnote)
            .buttonStyle(.borderless)
          #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(16)
      .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    #if DEBUG
      /// How bad the problem is, for the people testing internal builds.
      private var severityMenu: some View {
        HStack {
          Label("Severity", systemImage: "flag")
            .font(.headline)
          Spacer()
          Menu {
            ForEach(FeedbackSeverity.allCases.reversed(), id: \.self) { level in
              Button { severity = level } label: {
                if severity == level {
                  Label(level.title, systemImage: "checkmark")
                } else {
                  Text(level.title)
                }
                Text(level.detail)
              }
            }
          } label: {
            HStack(spacing: 6) {
              Circle().fill(severity.color).frame(width: 10, height: 10)
              Text(severity.title)
              Image(systemName: "chevron.up.chevron.down").font(.caption)
            }
            .font(.subheadline.weight(.semibold))
          }
          .buttonStyle(.glass)
          .sensoryFeedback(.selection, trigger: severity)
        }
        .padding(16)
        .background(.background.secondary.opacity(0.6), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      }
    #endif



    /// The picture the report carries: a developer's library image, else
    /// the screenshot.
    private var picture: UIImage? { libraryImage ?? screenshot }

    /// Reads the image a developer picked into ``libraryImage``.
    private func loadLibraryImage() async {
      guard let item = libraryItem else { return }
      do {
        guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
          toasts.showError("Couldn't use that image: it has no picture this device can read.")
          return
        }
        withAnimation(.snappy) {
          libraryImage = image
          includesScreenshot = true
        }
      } catch {
        toasts.showError("Couldn't read the image: \(error.localizedDescription)")
      }
    }

    private var prompt: String {
      kind == .bug ? "What went wrong? What did you expect?" : "What would make Harmony better?"
    }

    private var footnote: String {
      var parts = ["your device model", "the app version"]
      if picture != nil, includesScreenshot { parts.insert("the screenshot", at: 0) }
      return "Sent with \(ListFormatter.localizedString(byJoining: parts)), so we can see what you saw."
    }

    private var canSend: Bool {
      !sending && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (picture != nil && includesScreenshot))
    }

    private func send() async {
      sending = true
      defer { sending = false }
      do {
        let report = app.minter.id()
        var location: String?
        if let screenshot = picture, includesScreenshot, let files = app.files, let data = screenshot.jpegData(compressionQuality: 0.8) {
          location = try await files.upload(data, file: app.minter.id())
        }
        try await app.connection.sendFeedback(FeedbackReportSave(
          report: report, kind: kind, text: text, screenshot: location, device: context.device,
          system: context.system, app: context.app, screen: context.screen, conversation: context.conversation,
          severity: Self.isInternal && kind == .bug ? severity : nil, at: Int64((Date().timeIntervalSince1970 * 1000).rounded())))
        toasts.show(kind == .bug ? "Thanks, your report is on its way" : "Thanks for the idea")
        dismiss()
      } catch {
        toasts.showError("Couldn't send it: \(error.localizedDescription)")
      }
    }
  }

  extension FeedbackSheet {
    /// Whether this is an internal build, whose reports carry a severity.
    #if DEBUG
      static let isInternal = true
    #else
      static let isInternal = false
    #endif
  }

  extension FeedbackSeverity {
    var title: String {
      switch self {
      case .minor: "Minor"
      case .moderate: "Moderate"
      case .major: "Major"
      case .critical: "Critical"
      }
    }

    var detail: String {
      switch self {
      case .minor: "Cosmetic. Worth fixing, nothing is in the way."
      case .moderate: "Gets in the way, but there's a way around it."
      case .major: "Breaks something people rely on."
      case .critical: "Blocks the app, loses data or crashes. Fix first."
      }
    }

    var color: Color {
      switch self {
      case .minor: .green
      case .moderate: .yellow
      case .major: .orange
      case .critical: .red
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
    @Environment(ToastCenter.self) private var toasts

    func body(content: Content) -> some View {
      content
        // A shake is feedback, not Undo: with shake-to-undo a focused text
        // field took the shake and the sheet never opened.
        .onAppear { UIApplication.shared.applicationSupportsShakeToEdit = false }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { note in
          guard let window = note.object as? UIWindow else { return }
          FeedbackPresenter.present(from: window, app: app, toasts: toasts)
        }
    }
  }

  /// Presents the feedback sheet over whatever is on screen.
  ///
  /// It is presented by UIKit from the top of the window's presentations,
  /// not by a `.sheet` on the root view: a root `.sheet` cannot present
  /// while any other sheet or cover is up, and its state then stayed
  /// "shown", so after one shake over a sheet no shake worked again.
  @MainActor
  enum FeedbackPresenter {
    static func present(from window: UIWindow, app: AppModel, toasts: ToastCenter) {
      guard var top = window.rootViewController else { return }
      while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
      // One feedback sheet at a time.
      guard !(top is FeedbackHostingController), !top.isBeingPresented else { return }
      // The picture is taken before the sheet shows, so it is of the app.
      let screenshot = window.snapshot()
      let sheet = FeedbackHostingController(
        rootView: AnyView(
          FeedbackSheet(screenshot: screenshot, context: FeedbackContext(app: app))
            .environment(app)
            .environment(toasts)))
      sheet.modalPresentationStyle = .pageSheet
      if let presentation = sheet.sheetPresentationController {
        presentation.detents = [.medium(), .large()]
        presentation.prefersGrabberVisible = true
      }
      top.present(sheet, animated: true)
    }
  }

  /// The feedback sheet's controller, recognized so a second shake does not
  /// stack another.
  final class FeedbackHostingController: UIHostingController<AnyView> {}
#endif
