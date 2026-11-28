import HarmonyCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import _PhotosUI_SwiftUI

/// The composer's +: on iOS the floating add menu (Camera, Photos, Files,
/// Library) over the held keyboard; on macOS a menu. What is picked waits in
/// `attachments` until the message is sent. Without `attachments` the
/// button shows disabled.
struct ComposerAddButton: View {
  let attachments: ComposerAttachments?
  /// The composer's frame in the window; the iOS add menu lines up with it.
  var composerFrame: CGRect?
  @State private var importingFiles = false
  @State private var pickingPhotos = false
  @State private var pickingLibrary = false
  @State private var showingApps = false
  @State private var showingDeveloper = false
  @AppStorage(AddMenuStyle.nativeKey) private var nativeAddMenu = false
  @State private var photoItems: [PhotosPickerItem] = []
  /// Files picked in the importer; `.task(id:)` below reads them.
  @State private var pickedFiles: [URL] = []
  @Environment(ToastCenter.self) private var toasts

  var body: some View {
    menu
      .fileImporter(isPresented: $importingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
        switch result {
        case .success(let urls): pickedFiles = urls
        case .failure(let error): toasts.show("Couldn't open the files: \(error.localizedDescription)")
        }
      }
      .photosPicker(isPresented: $pickingPhotos, selection: $photoItems, maxSelectionCount: nil, matching: .images)
      .sheet(isPresented: $pickingLibrary) {
        LibraryPickerSheet(onUpload: { importingFiles = true }) { files in
          attachments?.add(files.map { PendingAttachment(stored: $0.attachmentRecord) })
        }
      }
      .sheet(isPresented: $showingApps) {
        AppsScreen(close: { showingApps = false })
      }
      .sheet(isPresented: $showingDeveloper) {
        NavigationStack { DeveloperSettingsView() }
      }
      .task(id: pickedFiles) { await importFiles() }
      .task(id: photoItems) { await importPhotos() }
  }

  @ViewBuilder private var menu: some View {
    #if os(iOS)
      if nativeAddMenu {
        nativeMenu
      } else {
        cardMenu
      }
    #else
      nativeMenu
    #endif
  }

  #if os(iOS)
    /// Harmony's card over the keyboard, which expands into the inline
    /// camera and photos.
    private var cardMenu: some View {
      AddMenuButton(
        items: [
          AddMenuItem(title: "Files", icon: "paperclip") { importingFiles = true },
          AddMenuItem(title: "Library", icon: "books.vertical") { pickingLibrary = true },
          AddMenuItem(title: "Apps", icon: "square.grid.2x2") { showingApps = true },
          AddMenuItem(title: "Developer", icon: "hammer") { showingDeveloper = true },
        ],
        attachPhoto: attachments.map { attachments in { data in attachments.addPhoto(data) } },
        allPhotos: { pickingPhotos = true },
        composerFrame: composerFrame,
        isEnabled: attachments != nil
      ) { label }
      .frame(width: 44, height: 44)
      .accessibilityLabel("Add attachment")
    }
  #endif

  /// The system's own menu: the macOS +, and on iOS the developer setting's
  /// alternative to the card.
  private var nativeMenu: some View {
    Menu {
      Group {
        Button("Photos", systemImage: "photo") { pickingPhotos = true }
        Button("Files", systemImage: "paperclip") { importingFiles = true }
        Button("Library", systemImage: "books.vertical") { pickingLibrary = true }
        Button("Apps", systemImage: "square.grid.2x2") { showingApps = true }
        Button("Developer", systemImage: "hammer") { showingDeveloper = true }
      }
      // Large rows, not the small default most apps show: the menu's rows
      // follow the text size of its content.
      .dynamicTypeSize(.xxxLarge)
    } label: {
      label
    }
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .disabled(attachments == nil)
    .accessibilityLabel("Add attachment")
  }

  private var label: some View {
    Image(systemName: "plus")
      .font(.callout)
      .frame(width: 38, height: 38)
      .foregroundStyle(Color.harmonySurfaceForeground.opacity(attachments == nil ? 0.35 : 0.8))
      // The open add menu draws its own + that rides out under the glass.
      .opacity(AddMenuPresence.shared.isOpen ? 0 : 1)
      .frame(width: 44, height: 44)
      .contentShape(Circle())
  }

  private func importFiles() async {
    guard !pickedFiles.isEmpty else { return }
    do {
      attachments?.add(try await AttachmentImports.attachments(from: pickedFiles))
    } catch {
      toasts.show("Couldn't read the files: \(error.localizedDescription)")
    }
    pickedFiles = []
  }

  private func importPhotos() async {
    guard !photoItems.isEmpty else { return }
    var imported: [PendingAttachment] = []
    for item in photoItems {
      do {
        guard let data = try await item.loadTransferable(type: Data.self) else { continue }
        imported.append(AttachmentImports.photo(data, type: item.supportedContentTypes.first))
      } catch {
        toasts.show("Couldn't read a photo: \(error.localizedDescription)")
      }
    }
    attachments?.add(imported)
    photoItems = []
  }
}
