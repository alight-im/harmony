#if os(iOS)
  import AlightUIOutsiderUI
  import HarmonyClient
  import HarmonyCore
  import PhotosUI
  import SwiftUI
  import UIKit

  /// The sheet a shake opens: a bug or an idea, what the person writes, the
  /// screenshot taken as they shook (which they can look at or leave out)
  /// and any images they add from Photos. A translucent glass sheet over the
  /// app it reports on. Internal (debug) builds add a severity menu for
  /// problems (docs/DATA.md, Feedback reports).
  struct FeedbackSheet: View {
    let screenshot: UIImage?
    let context: FeedbackContext
    @Environment(AppModel.self) private var app
    @Environment(\.showBanner) private var showBanner
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FeedbackKind.bug
    @State private var text = ""
    /// How bad a problem is, chosen in internal builds.
    @State private var severity = FeedbackSeverity.moderate
    @State private var includesScreenshot = true
    /// The picture shown whole in the shared viewer.
    @State private var viewed: ViewedImage?
    @Namespace private var zoom
    /// The images added from Photos, in the order added.
    @State private var addedImages: [FeedbackImage] = []
    /// What the Photos picker just chose; read into ``addedImages`` and
    /// cleared, so the picker opens empty each time.
    @State private var pickedItems: [PhotosPickerItem] = []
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
      .task(id: pickedItems) { await addPickedImages() }
      .onAppear { writing = true }
    }

    /// What the person writes over the pictures the report carries, in one
    /// card: each picture opens whole and can be left out, and more can be
    /// added from Photos.
    private var report: some View {
      VStack(alignment: .leading, spacing: 12) {
        TextField(prompt, text: $text, axis: .vertical)
          .lineLimit(5...12)
          .focused($writing)
          .font(.body)
        if !pictures.isEmpty {
          ScrollView(.horizontal) {
            HStack(spacing: 14) {
              ForEach(pictures) { picture in
                thumbnail(picture)
                  .transition(.scale(scale: 0.8).combined(with: .opacity))
              }
            }
            // Room for each picture's shadow and its remove button.
            .padding(.vertical, 10)
            .padding(.trailing, 10)
          }
          .scrollIndicators(.hidden)
          .scrollClipDisabled()
        }
        HStack(spacing: 16) {
          if screenshot != nil, !includesScreenshot {
            Button("Add the Screenshot Back", systemImage: "photo") {
              withAnimation(.snappy) { includesScreenshot = true }
            }
          }
          PhotosPicker(selection: $pickedItems, matching: .images) {
            Label("Add Images", systemImage: "photo.badge.plus")
          }
          .disabled(sending)
        }
        .font(.footnote)
        .buttonStyle(.borderless)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .alightSurface(.tinted(Color.alightRaised.opacity(0.6)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// One picture: tapped, it opens whole; its button leaves it out.
    private func thumbnail(_ picture: FeedbackImage) -> some View {
      Button {
        if let cgImage = picture.image.cgImage {
          viewed = ViewedImage(id: picture.id, content: .picture(cgImage), filename: "Screenshot")
        }
      } label: {
        Image(uiImage: picture.image)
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
      .imageViewerSource(picture.id, in: zoom)
      .overlay(alignment: .topTrailing) {
        Button {
          withAnimation(.snappy) { remove(picture) }
        } label: {
          Image(systemName: "xmark")
            .font(.caption2.weight(.bold))
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .offset(x: 8, y: -8)
        .accessibilityLabel(picture.id == FeedbackImage.screenshotID ? "Leave out the screenshot" : "Remove the image")
      }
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
        .alightSurface(.tinted(Color.alightRaised.opacity(0.6)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      }
    #endif



    /// The pictures the report carries, in order: the screenshot unless
    /// left out, then the images added from Photos.
    private var pictures: [FeedbackImage] {
      let shot = screenshot.flatMap { includesScreenshot ? FeedbackImage(id: FeedbackImage.screenshotID, image: $0) : nil }
      return (shot.map { [$0] } ?? []) + addedImages
    }

    /// Leaves `picture` out of the report.
    private func remove(_ picture: FeedbackImage) {
      if picture.id == FeedbackImage.screenshotID {
        includesScreenshot = false
      } else {
        addedImages.removeAll { $0.id == picture.id }
      }
    }

    /// Reads the images just picked in Photos into ``addedImages``, after
    /// the ones already there, then clears the picker's selection. It is
    /// cleared only once every image is read: clearing changes this task's
    /// id, which would cancel the reading still under way.
    private func addPickedImages() async {
      guard !pickedItems.isEmpty else { return }
      for item in pickedItems {
        do {
          guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            showBanner(.error("Couldn't add an image: it has no picture this device can read."))
            continue
          }
          withAnimation(.snappy) { addedImages.append(FeedbackImage(id: app.minter.id(), image: image)) }
        } catch is CancellationError {
          // The sheet closed or the person picked again; the new pick is read instead.
          return
        } catch {
          showBanner(.error("Couldn't read an image from Photos: \(error.localizedDescription)"))
        }
      }
      pickedItems = []
    }

    private var prompt: String {
      kind == .bug ? "What went wrong? What did you expect?" : "What would make Harmony better?"
    }

    private var footnote: String {
      var parts = ["your device model", "the app version"]
      if !pictures.isEmpty { parts.insert(pictures.count == 1 ? "the picture" : "the pictures", at: 0) }
      return "Sent with \(ListFormatter.localizedString(byJoining: parts)), so we can see what you saw."
    }

    private var canSend: Bool {
      !sending && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pictures.isEmpty)
    }

    private func send() async {
      sending = true
      defer { sending = false }
      do {
        let report = app.minter.id()
        // Each picture is uploaded first, in order; the report names the
        // first as its screenshot and the rest after it.
        var locations: [String] = []
        for picture in pictures {
          guard let files = app.files else { throw FeedbackSendFailure.noFileStore }
          guard let data = picture.image.jpegData(compressionQuality: 0.8) else {
            throw FeedbackSendFailure.unencodableImage
          }
          locations.append(try await files.upload(data, file: app.minter.id()))
        }
        try await app.connection.sendFeedback(FeedbackReportSave(
          report: report, kind: kind, text: text, screenshot: locations.first, device: context.device,
          system: context.system, app: context.app, screen: context.screen, conversation: context.conversation,
          severity: Self.isInternal && kind == .bug ? severity : nil, at: Int64((Date().timeIntervalSince1970 * 1000).rounded()),
          additionalScreenshots: locations.count > 1 ? Array(locations.dropFirst()) : nil))
        showBanner(kind == .bug ? "Thanks, your report is on its way" : "Thanks for the idea")
        dismiss()
      } catch {
        showBanner(.error("Couldn't send it: \(error.localizedDescription)"))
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
    @Environment(\.showBanner) private var showBanner

    func body(content: Content) -> some View {
      content
        // A shake is feedback, not Undo: with shake-to-undo a focused text
        // field took the shake and the sheet never opened.
        .onAppear { UIApplication.shared.applicationSupportsShakeToEdit = false }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { note in
          guard let window = note.object as? UIWindow else { return }
          FeedbackPresenter.present(from: window, app: app, showBanner: showBanner)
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
    static func present(from window: UIWindow, app: AppModel, showBanner: ShowBannerAction) {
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
            .environment(\.showBanner, showBanner)))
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
