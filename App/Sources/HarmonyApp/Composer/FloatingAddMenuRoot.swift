#if os(iOS)
  import HarmonyUI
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
    /// up with its leading edge.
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
    /// Whether the glass shows: in at once on open, out after the close has
    /// shrunk it back to the circle around the + button.
    @State private var glassShown = false
    /// Whether the moving + shows: it rides out under the glass on open and
    /// fades back in, at home, as the circle goes on close.
    @State private var plusShown = true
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
        // Measured off ChatGPT's (60 fps, 3 px a point): the glass starts as
        // a circle around the + button and its frame springs out to the
        // menu, the rows growing with it, while the + slides out to the
        // right under it. Closing collapses it back to the circle around
        // the + at home, then the circle goes and the + shows again.
        let frame = shown || panel != .menu || landing != nil ? target : seedFrame(for: target)
        ZStack(alignment: .topLeading) {
          Color.black.opacity(0.001)
            .onTapGesture { close(nil) }
          Image(systemName: "plus")
            .font(.callout)
            .foregroundStyle(Color.harmonySurfaceForeground.opacity(0.8))
            .position(x: anchor.midX + (shown ? Self.plusTravel : 0), y: anchor.midY)
            .opacity(plusShown ? 1 : 0)
            .allowsHitTesting(false)
          card(frame: frame, target: target, panelFrame: panelFrame(in: proxy.size))
            .opacity(glassShown ? 1 : 0)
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
        cornerRadius: shown || panel != .menu ? cornerRadius : Self.seedSide / 2, style: .continuous)
      // The + button's center inside the open card: the rows grow from it.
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
              if first { open() }
            }
            // The rows grow with the glass from the + and come into focus.
            .scaleEffect(shown ? 1 : Self.seedSide / AddMenuCard.width, anchor: plus)
            .blur(radius: shown ? 0 : Self.seedBlur)
            .offset(x: target.minX - frame.minX, y: target.minY - frame.minY)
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
      // As ChatGPT's: on the composer's leading edge, centered on the +
      // button (its middle 4 points below the button's), reaching well past
      // the composer's top and bottom, over the keyboard or the tab bar; held
      // in only by the screen's edges.
      let margin: CGFloat = 16
      let x = composer?.minX ?? anchor.minX - 8
      let y = min(max(anchor.midY + 4 - cardHeight / 2, margin + 50), size.height - cardHeight - margin)
      return CGRect(x: x, y: y, width: AddMenuCard.width, height: cardHeight)
    }

    /// The closed glass, measured off ChatGPT's: a 64-point blob on the
    /// card's leading edge, level with the + button. The card's leading edge
    /// never moves, so the menu grows, and overshoots, to the right and down.
    static let seedSide: CGFloat = 64

    private func seedFrame(for target: CGRect) -> CGRect {
      CGRect(
        x: target.minX, y: anchor.midY - Self.seedSide / 2, width: Self.seedSide, height: Self.seedSide)
    }

    /// How far right the + slides under the glass as the menu opens
    /// (measured off ChatGPT's: 35 to 75 points in 50 ms, still moving).
    static let plusTravel: CGFloat = 60

    /// How blurred the rows start; they come into focus as the glass grows.
    static let seedBlur: CGFloat = 4

    /// Opening, measured off ChatGPT's: a spring just short of critically
    /// damped, half way in 50 ms, 95% in 150 ms, a 1% overshoot, settled
    /// by about 350 ms.
    static let open = Animation.spring(response: 0.2, dampingFraction: 0.88)

    /// Closing, measured off ChatGPT's: a 0.14 s ease-in-out back to the
    /// circle around the + button.
    static let closing = Animation.easeInOut(duration: 0.14)

    /// Then the circle goes as the + comes back, in about 70 ms.
    static let settle = Animation.easeOut(duration: 0.07)

    private func open() {
      withAnimation(.easeOut(duration: 0.05)) { glassShown = true }
      withAnimation(Self.open) { shown = true }
      // The + greys out under the glass as it rides out.
      withAnimation(.easeIn(duration: 0.12)) { plusShown = false }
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
      withAnimation(Self.closing) {
        shown = false
      } completion: {
        withAnimation(Self.settle) {
          glassShown = false
          plusShown = true
        } completion: {
          finish(item)
        }
      }
    }
  }
#endif
