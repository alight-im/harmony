#if os(iOS)
  import Photos
  import AlightUIOutsiderUI
  import SwiftUI
  import UIKit

  /// The recent photos the add menu expands into: a grid of the library's
  /// newest images to select from, back to the menu, and All Photos for the
  /// full picker until something is selected, then Add.
  struct InlinePhotoPanel: View {
    let onBack: () -> Void
    let onAllPhotos: () -> Void
    let onPick: ([Data]) -> Void

    private let photos = RecentPhotos.shared
    @State private var selected: [String] = []
    /// The selection being added; `.task(id:)` below loads its bytes.
    @State private var picking: [String]?

    /// Loads the grid ahead of time when access is already granted, so it is
    /// ready by the time Photos is tapped. Never prompts.
    static func prewarm() {
      let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
      guard status == .authorized || status == .limited else { return }
      Task { await RecentPhotos.shared.load() }
    }

    var body: some View {
      ZStack(alignment: .bottom) {
        if photos.denied {
          Text("Allow photo access in Settings, or open All Photos.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
              ForEach(photos.assets, id: \.localIdentifier) { asset in
                Button { toggle(asset) } label: {
                  PhotoCell(asset: asset, order: selected.firstIndex(of: asset.localIdentifier).map { $0 + 1 })
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.bottom, AlightMetrics.floatingButtonSize + 40)
          }
          .scrollIndicators(.hidden)
        }
        HStack {
          PanelRoundButton(symbol: "chevron.left", action: onBack)
          Spacer()
          Button(action: selected.isEmpty ? onAllPhotos : add) {
            Text(selected.isEmpty ? "All Photos" : "Add \(selected.count)")
              .font(.callout.weight(.semibold))
              .foregroundStyle(.white)
              .contentTransition(.numericText())
              .padding(.horizontal, 16)
              .frame(height: AlightMetrics.floatingButtonSize)
          }
          .buttonStyle(.plain)
          .alightSurface(PanelRoundButton.surface, in: Capsule())
        }
        .padding(20)
      }
      .task { await photos.load() }
      .task(id: picking) { await loadPicked() }
    }

    private func toggle(_ asset: PHAsset) {
      UISelectionFeedbackGenerator().selectionChanged()
      withAnimation(.snappy(duration: 0.2)) {
        if let index = selected.firstIndex(of: asset.localIdentifier) {
          selected.remove(at: index)
        } else {
          selected.append(asset.localIdentifier)
        }
      }
    }

    private func add() {
      guard picking == nil else { return }
      Haptics.tap(.light)
      picking = selected
    }

    private func loadPicked() async {
      guard let picking else { return }
      var images: [Data] = []
      for id in picking {
        guard let asset = photos.assets.first(where: { $0.localIdentifier == id }) else { continue }
        if let data = await RecentPhotos.imageData(asset) { images.append(data) }
      }
      guard !Task.isCancelled else { return }
      self.picking = nil
      if !images.isEmpty { onPick(images) }
    }
  }
#endif
