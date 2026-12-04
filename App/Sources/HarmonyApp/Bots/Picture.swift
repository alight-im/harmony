import AlightUIOutsiderUI
import Foundation
import CoreGraphics
import HarmonyCore
import HarmonyClient
import SwiftUI

/// Screenshots retain their proportions. Opening the thumbnail uses the original file.
struct Picture: View {
  let attachment: AttachmentRecord
  @Environment(AppModel.self) private var app
  @State private var decoded: CGImage?
  @State private var failure: String?
  @State private var viewing: ViewedImage?
  @Namespace private var zoom

  var body: some View {
    Button {
      viewing = .stored(attachment.attachment, filename: attachment.filename)
    } label: {
      Group {
        if let decoded {
          Image(decorative: decoded, scale: 1).resizable().scaledToFit()
        } else if failure != nil {
          Label(attachment.filename, systemImage: "photo.badge.exclamationmark")
        } else {
          ProgressView().frame(width: 120, height: 120)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
    }
    .buttonStyle(.plain)
    .imageViewerSource(attachment.attachment, in: zoom)
    .imageViewer($viewing, in: zoom)
    .accessibilityLabel("Open \(attachment.filename)")
    .errorBanner(failure)
    .task(id: attachment.attachment) {
      do {
        let key = attachment.attachment
        if let cached = app.decodedImages.image(file: key, maxPixels: 1280) {
          decoded = cached
          return
        }
        guard let files = app.files else { throw FileTransferError.status(0) }
        let bytes = try await files.data(for: key)
        guard let image = await AttachmentImageDecoder.image(from: bytes, maxPixels: 1280) else {
          throw CocoaError(.fileReadCorruptFile)
        }
        try Task.checkCancellation()
        app.decodedImages.insert(image, file: key, maxPixels: 1280)
        decoded = image
      } catch is CancellationError {
        return
      } catch {
        failure = "Couldn’t open \(attachment.filename). \(error)"
      }
    }
  }
}
