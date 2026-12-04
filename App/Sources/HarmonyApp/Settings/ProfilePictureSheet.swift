import AlightUIOutsiderUI
import HarmonyCore
import HarmonyClient
import PhotosUI
import SwiftUI
import _PhotosUI_SwiftUI

/// Where the person picks their own picture, as the Apple Account page does:
/// the picture large, then choosing a photo from the library or going back
/// to the initials. A chosen photo is scaled down, stored in the account's
/// file store and named in its preferences (docs/DATA.md, Library and
/// settings), so every device shows it.
struct ProfilePictureSheet: View {
  let name: String
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @State private var item: PhotosPickerItem?
  @State private var isSaving = false
  @State private var confirmingRemoval = false
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.verticalSizeClass) private var heightClass
  @State private var failure: String?

  /// The longest side a stored picture keeps, in pixels.
  private static let maxPixels: CGFloat = 1024

  var body: some View {
    NavigationStack {
      SheetList {
        Section {
          ProfilePicture(name: name, size: 132)
            .overlay {
              if isSaving { ProgressView().controlSize(.large) }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
        Section {
          PhotosPicker(selection: $item, matching: .images) {
            Label("Choose Photo", systemImage: "photo.on.rectangle")
          }
          if app.preferences.avatar != nil {
            Button(role: .destructive) { confirmingRemoval = true } label: {
              Label("Remove Photo", systemImage: "trash").foregroundStyle(.red)
            }
          }
        }
        .disabled(isSaving)
      }
      .scrollBounceBehavior(.basedOnSize)
      #if os(iOS)
        .scrollDisabled(!typeSize.isAccessibilitySize && heightClass != .compact)
      #endif
      .confirmationDialog("Remove profile picture?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
        Button("Remove Photo", role: .destructive) {
          isSaving = true
          Task {
            await app.preferences.setAvatar(nil)
            isSaving = false
          }
        }
        Button("Cancel", role: .cancel) {}
      }
      .navigationTitle("Profile Picture")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    #if os(iOS)
      .presentationDetents(typeSize.isAccessibilitySize || heightClass == .compact ? [.large] : [.height(430)])
      .presentationContentInteraction(.resizes)
      .presentationDragIndicator(.visible)
    #endif
    .task(id: item) {
      guard let item else { return }
      await save(item)
      self.item = nil
    }
    .errorBanner(failure)
  }

  /// Scales the picked photo down, stores it and makes it the account's
  /// picture.
  private func save(_ item: PhotosPickerItem) async {
    isSaving = true
    defer { isSaving = false }
    failure = nil
    do {
      guard let data = try await item.loadTransferable(type: Data.self) else {
        failure = "Couldn't set your picture: the photo has no image data."
        return
      }
      guard let jpeg = await AttachmentImageDecoder.jpeg(from: data, maxPixels: Self.maxPixels) else {
        failure = "Couldn't set your picture: the photo isn't an image this device can read."
        return
      }
      guard let files = app.files else {
        failure = "Couldn't set your picture: this device has no connection to the server's file store."
        return
      }
      let file = UUID().uuidString.lowercased()
      _ = try await files.upload(jpeg, file: file)
      await app.preferences.setAvatar(file)
    } catch is CancellationError {
      // The sheet closed while the photo was being stored: nothing changes.
      return
    } catch {
      failure = "Couldn't set your picture: \(error.localizedDescription)"
    }
  }
}
