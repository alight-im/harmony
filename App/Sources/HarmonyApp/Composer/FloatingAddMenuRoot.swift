#if os(iOS)
  import SwiftUI
  import UIKit

  /// The add menu's content: the card over the + button, which morphs into
  /// the inline camera or the recent photos, and lands a chosen photo on its
  /// composer thumbnail.
  struct FloatingAddMenuRoot: View {
    let items: [AddMenuItem]
    /// The + button's frame in the window: the card starts as it.
    let anchor: CGRect
    /// The composer's frame in the window, when known: the open card lines
    /// up with its leading edge and stays above its bottom edge.
    let composer: CGRect?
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
        let target = cardFrame(in: proxy.size)
        // Closed, the card is the + button itself; opening stretches its
        // frame and corners out to the menu while the + fades and the rows
        // grow out of where it was. Closing runs the same way back.
        let frame = shown || panel != .menu || landing != nil ? target : anchor
        ZStack(alignment: .topLeading) {
          Color.black.opacity(0.001)
            .onTapGesture { close(nil) }
          card(frame: frame, target: target, panelFrame: panelFrame(in: proxy.size))
            // The glass shows quickly over the +, then the shape keeps moving.
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: shown ? 0.12 : 0.2), value: shown)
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
    private func card(frame: CGRect, target: CGRect, panelFrame: CGRect) -> some View {
      let shape = RoundedRectangle(
        cornerRadius: shown || panel != .menu ? cornerRadius : anchor.height / 2, style: .continuous)
      // Where the + button's center is, inside the open card.
      let plus = UnitPoint(
        x: target.width > 0 ? (anchor.midX - target.minX) / target.width : 0,
        y: target.height > 0 ? (anchor.midY - target.minY) / target.height : 0.5)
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
            // The rows grow out of the + and come into focus.
            .scaleEffect(shown ? 1 : Self.seedScale, anchor: plus)
            .blur(radius: shown ? 0 : Self.seedBlur)
            .opacity(shown && panel == .menu ? 1 : 0)
            .offset(x: target.minX - frame.minX, y: target.minY - frame.minY)
            .allowsHitTesting(panel == .menu)
          // The + the card starts as, fading out as the menu comes in.
          Image(systemName: "plus")
            .font(.callout)
            .foregroundStyle(Color.harmonySurfaceForeground.opacity(0.8))
            .scaleEffect(shown ? 0.6 : 1)
            .blur(radius: shown ? 4 : 0)
            .opacity(shown ? 0 : 1)
            .position(x: anchor.midX - frame.minX, y: anchor.midY - frame.minY)
            .allowsHitTesting(false)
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
      // On the composer's leading edge, centered on the + button but never
      // below the composer's bottom edge or off the screen.
      let margin: CGFloat = 16
      let x = composer?.minX ?? anchor.minX - 8
      let bottom = min(composer?.maxY ?? size.height - margin, size.height - margin)
      let y = min(max(anchor.midY - cardHeight / 2, margin + 50), bottom - cardHeight)
      return CGRect(x: x, y: y, width: AddMenuCard.width, height: cardHeight)
    }

    /// How small the rows start, against their open size, as they grow out
    /// of the + button.
    static let seedScale: CGFloat = 0.35

    /// How blurred the rows start; they come into focus as they grow.
    static let seedBlur: CGFloat = 10

    /// Opening: an underdamped spring that takes about 250 ms to reach the
    /// menu, overshoots by a few percent and settles by about 450 ms.
    static let open = Animation.spring(response: 0.4, dampingFraction: 0.78)

    /// Closing: back into the + button in about 300 ms, with no overshoot.
    static let closing = Animation.spring(response: 0.32, dampingFraction: 1)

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
