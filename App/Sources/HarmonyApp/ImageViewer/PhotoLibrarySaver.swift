import HarmonyCore
import HarmonyClient
import Foundation
import Photos

/// Saves pictures into the person's photo library, asking only for the
/// add-only access a download needs (`NSPhotoLibraryAddUsageDescription`).
enum PhotoLibrarySaver {
  /// Why a picture could not be saved.
  enum Failure: Error, LocalizedError {
    case notAllowed(PHAuthorizationStatus)

    var errorDescription: String? {
      switch self {
      case .notAllowed(let status):
        "Harmony may not add to your photo library (access is \(status.rawValue)); allow it in Settings › Privacy › Photos."
      }
    }
  }

  /// Adds `data`, an encoded picture, to the photo library as a new photo.
  static func save(_ data: Data) async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else { throw Failure.notAllowed(status) }
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
    }
  }
}
