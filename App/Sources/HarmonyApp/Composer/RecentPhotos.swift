#if os(iOS)
  import Photos
  import UIKit

  /// Recent library photos for the add menu. Shared so the grid reopens with
  /// its assets and thumbnails already in memory.
  @MainActor
  @Observable
  final class RecentPhotos {
    static let shared = RecentPhotos()

    var assets: [PHAsset] = []
    var denied = false

    private static let manager = PHCachingImageManager()
    private static let thumbnails = RenderingCache<String, UIImage>(count: 24, bytes: 12 * 1024 * 1024)
    private static var generation = 0

    static func releaseMemory() {
      generation &+= 1
      manager.stopCachingImagesForAllAssets()
      thumbnails.removeAll()
    }
    private static let thumbnailSide: CGFloat = 420
    private static var targetSize: CGSize { CGSize(width: thumbnailSide, height: thumbnailSide) }
    private static var thumbnailOptions: PHImageRequestOptions {
      let options = PHImageRequestOptions()
      options.deliveryMode = .highQualityFormat
      options.resizeMode = .fast
      options.isNetworkAccessAllowed = true
      return options
    }

    func load() async {
      var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
      if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
      guard status == .authorized || status == .limited else {
        denied = true
        return
      }
      let options = PHFetchOptions()
      options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
      options.fetchLimit = 120
      let result = PHAsset.fetchAssets(with: .image, options: options)
      var assets: [PHAsset] = []
      result.enumerateObjects { asset, _, _ in assets.append(asset) }
      if assets.map(\.localIdentifier) != self.assets.map(\.localIdentifier) { self.assets = assets }
      Self.manager.stopCachingImagesForAllAssets()
      Self.manager.startCachingImages(
        for: Array(assets.prefix(9)), targetSize: Self.targetSize, contentMode: .aspectFill,
        options: Self.thumbnailOptions)
    }

    static func cachedThumbnail(_ asset: PHAsset) -> UIImage? {
      thumbnails[asset.localIdentifier]
    }

    static func thumbnail(_ asset: PHAsset) async -> UIImage? {
      if let cached = cachedThumbnail(asset) { return cached }
      let started = generation
      // PhotoKit answers through a callback; this is its only form.
      let image: UIImage? = await withCheckedContinuation { continuation in
        manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: thumbnailOptions) {
          image, _ in
          // High quality delivery calls back once.
          continuation.resume(returning: image)
        }
      }
      guard !Task.isCancelled else { return nil }
      if let image, let cg = image.cgImage, generation == started {
        thumbnails.insert(image, for: asset.localIdentifier, cost: cg.height * cg.bytesPerRow)
      }
      return image
    }

    static func imageData(_ asset: PHAsset) async -> Data? {
      let options = PHImageRequestOptions()
      options.deliveryMode = .highQualityFormat
      options.isNetworkAccessAllowed = true
      return await withCheckedContinuation { continuation in
        manager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
          continuation.resume(returning: data)
        }
      }
    }
  }
#endif
