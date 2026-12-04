#if os(iOS)
  import Photos
  import AlightUIOutsiderUI
  import SwiftUI

  /// One recent photo in the add menu's grid, with its place in the
  /// selection.
  struct PhotoCell: View {
    let asset: PHAsset
    /// Its place in the selection, from 1, or nil when not selected.
    let order: Int?
    @State private var image: UIImage?

    init(asset: PHAsset, order: Int?) {
      self.asset = asset
      self.order = order
      _image = State(initialValue: RecentPhotos.cachedThumbnail(asset))
    }

    var body: some View {
      Color.secondary.opacity(0.08)
        .aspectRatio(1, contentMode: .fit)
        .overlay {
          if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .clipped()
        .overlay {
          if order != nil { Rectangle().fill(.black.opacity(0.25)) }
        }
        .overlay(alignment: .topTrailing) { badge.padding(6) }
        .contentShape(Rectangle())
        .task(id: asset.localIdentifier) {
          if image == nil, let thumbnail = await RecentPhotos.thumbnail(asset), !Task.isCancelled {
            image = thumbnail
          }
        }
        .onDisappear { image = nil }
    }

    @ViewBuilder private var badge: some View {
      if let order {
        Text("\(order)")
          .font(.system(size: 13, weight: .bold))
          .foregroundStyle(.black)
          .frame(width: 24, height: 24)
          .alightSurface(.tinted(Color.primary), in: Circle())
          .overlay(Circle().stroke(.white, lineWidth: 1.5))
      }
    }
  }
#endif
