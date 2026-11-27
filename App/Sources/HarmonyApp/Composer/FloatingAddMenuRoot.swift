#if os(iOS)
  import SwiftUI
  import UIKit

  /// The add menu's content: the card over the + button, which morphs into
  /// the inline camera or the recent photos, and lands a chosen photo on its
  /// composer thumbnail.
  struct FloatingAddMenuRoot: View {
    let items: [AddMenuItem]
    let anchor: CGRect
    /// When set, the menu leads with Camera and Photos, which expand the
    /// card into an inline camera or photo grid instead of closing it.
    let attachPhoto: ((Data) -> String)?
    let allPhotos: (() -> Void)?
    /// Hides the real keyboard again when it comes back while the menu is up.
    let hideKeyboard: () -> Void
    let finish: (AddMenuItem?) -> Void

    private enum Panel { case menu, camera, photos }

    @State private var shown = false
    @State private var panel = Panel.menu
    @State private var photo: CGImage?
    /// The thumbnail a chosen photo is landing on.
    @State private var landingID: String?
    @State private var landing: CGRect?
    @State private var cardHeight: CGFloat = 0
    @State private var cameraItem = AddMenuItem(title: "Camera", icon: "camera") {}
    @State private var photosItem = AddMenuItem(title: "Photos", icon: "photo") {}

    private var menuItems: [AddMenuItem] {
      guard attachPhoto != nil else { return items }
      var inline: [AddMenuItem] = []
      if CameraSession.isAvailable { inline.append(cameraItem) }
      if allPhotos != nil { inline.append(photosItem) }
      return inline + items
    }

    private var morph: Animation { .spring(duration: 0.45, bounce: 0.15) }

    var body: some View {
      GeometryReader { proxy in
        let frame = cardFrame(in: proxy.size)
        ZStack(alignment: .topLeading) {
          Color.black.opacity(0.001)
            .onTapGesture { close(nil) }
          // The whole card, shape and contents together, grows out of the +
          // button: it scales from its leading edge level with the button,
          // coming into focus as it grows, and shrinks back into it on close.
          card(frame: frame, panelFrame: panelFrame(in: proxy.size))
            .scaleEffect(shown ? 1 : Self.seedScale, anchor: growthAnchor(for: frame))
            .blur(radius: shown ? 0 : Self.seedBlur)
            .opacity(shown ? 1 : 0)
            .offset(x: frame.minX, y: frame.minY)
            .allowsHitTesting(shown)
        }
      }
      .ignoresSafeArea()
      // Coming back to the app, or the keyboard showing again, puts the real
      // keyboard over the menu; hide it once more.
      .task {
        for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardDidShowNotification) {
          hideKeyboard()
        }
      }
      .task {
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
          hideKeyboard()
        }
      }
      .task(id: landingID) { await landOnSlot() }
    }

    /// One shape morphs between the menu and a panel: its frame, corner
    /// radius and fill animate together, and the panel is revealed by the
    /// growing clip rather than faded in.
    private func card(frame: CGRect, panelFrame: CGRect) -> some View {
      let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      return ZStack(alignment: .topLeading) {
        Color.clear
          .glassEffect(AddMenuCard.glass, in: shape)
          .shadow(color: .black.opacity(0.08), radius: 40, y: 12)
        shape.fill(.black).opacity(panel == .camera ? 1 : 0)
        shape.fill(Color.harmonySystemBackground).opacity(panel == .photos ? 1 : 0)
        ZStack(alignment: .topLeading) {
          AddMenuCard(items: menuItems, select: select)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
              let first = cardHeight == 0
              cardHeight = height
              if first { withAnimation(Self.open) { shown = true } }
            }
            .opacity(panel == .menu ? 1 : 0)
            .allowsHitTesting(panel == .menu)
          if let attachPhoto {
            switch panel {
            case .menu:
              EmptyView()
            case .camera:
              InlineCameraCard(
                onBack: { withAnimation(morph) { panel = .menu } },
                onClose: { close(nil) },
                onCapture: { data in land(attachPhoto(data), photo: data) }
              )
              .frame(width: panelFrame.width, height: panelFrame.height)
              .transition(.identity)
            case .photos:
              InlinePhotoPanel(
                onBack: { withAnimation(morph) { panel = .menu } },
                onAllPhotos: {
                  close(nil)
                  allPhotos?()
                },
                onPick: { images in
                  guard let first = images.first else { return }
                  let id = attachPhoto(first)
                  for data in images.dropFirst() { _ = attachPhoto(data) }
                  land(id, photo: first)
                }
              )
              .frame(width: panelFrame.width, height: panelFrame.height)
              .transition(.identity)
            }
          }
        }
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .overlay {
          if let photo { Image(decorative: photo, scale: 1).resizable().scaledToFill() }
        }
        .clipShape(shape)
      }
      .frame(width: frame.width, height: frame.height)
    }

    private func select(_ item: AddMenuItem) {
      if item.id == cameraItem.id {
        withAnimation(morph) { panel = .camera }
      } else if item.id == photosItem.id {
        withAnimation(morph) { panel = .photos }
      } else {
        close(item)
      }
    }

    /// The camera and photos fill the lower part of the screen, over the
    /// keyboard.
    private func panelFrame(in size: CGSize) -> CGRect {
      let margin: CGFloat = 12
      let height = (size.height * 0.58).rounded()
      return CGRect(x: margin, y: size.height - height - margin, width: size.width - 2 * margin, height: height)
    }

    private var cornerRadius: CGFloat {
      if landing != nil { return 16 }
      return panel == .menu ? AddMenuCard.cornerRadius : InlineCameraCard.cornerRadius
    }

    /// The menu sits over the + button, vertically centered on it, with its
    /// left edge on the composer's.
    private func cardFrame(in size: CGSize) -> CGRect {
      if let landing { return landing }
      if panel != .menu { return panelFrame(in: size) }
      // The composer is padded 8pt around the + button.
      let x = anchor.minX - 8
      let margin: CGFloat = 16
      let y = min(max(anchor.midY - cardHeight / 2, margin + 50), size.height - cardHeight - margin)
      return CGRect(x: x, y: y, width: AddMenuCard.width, height: cardHeight)
    }

    /// How small the closed card is, against the open one: about the + button's
    /// size, so the card seems to come out of it.
    static let seedScale: CGFloat = 0.3

    /// How blurred the closed card is; it comes into focus as it grows.
    static let seedBlur: CGFloat = 8

    /// Opening: an underdamped spring, fast enough to cover most of the way
    /// in about 120 ms, that overshoots by a few percent and settles by
    /// about 150 ms later.
    static let open = Animation.spring(response: 0.26, dampingFraction: 0.74)

    /// Closing: a critically damped spring back into the + button in about
    /// 170 ms, with no overshoot.
    static let closing = Animation.spring(response: 0.22, dampingFraction: 1)

    /// The point the card grows from and shrinks into: its leading edge,
    /// level with the + button's center.
    private func growthAnchor(for frame: CGRect) -> UnitPoint {
      guard frame.height > 0 else { return .leading }
      return UnitPoint(x: 0, y: min(max((anchor.midY - frame.minY) / frame.height, 0), 1))
    }

    /// Freezes the card on the photo, then morphs it into the thumbnail slot
    /// the composer makes for it, and reveals the real thumbnail.
    private func land(_ id: String, photo data: Data) {
      AttachmentLanding.shared.incoming.insert(id)
      photo = UIImage(data: data)?.cgImage
      landingID = id
    }

    private func landOnSlot() async {
      guard let id = landingID else { return }
      let spots = AttachmentLanding.shared
      for _ in 0..<12 {
        if let target = spots.frames[id] {
          withAnimation(.spring(duration: 0.5, bounce: 0.1)) { landing = target } completion: {
            spots.incoming.remove(id)
            finish(nil)
          }
          return
        }
        do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
      }
      spots.incoming.remove(id)
      close(nil)
    }

    private func close(_ item: AddMenuItem?) {
      withAnimation(Self.closing) { shown = false } completion: { finish(item) }
    }
  }
#endif
