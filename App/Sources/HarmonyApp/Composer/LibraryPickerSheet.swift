import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

/// "Add files": upload something new, or attach files already in the
/// Library again without uploading them.
struct LibraryPickerSheet: View {
  let onUpload: () -> Void
  let onPick: ([FileRecord]) -> Void
  @Environment(AppModel.self) private var app

  var body: some View {
    LibraryPickerContent(library: LibraryModel(connection: app.connection), onUpload: onUpload, onPick: onPick)
  }
}

/// The sheet's content, built around one ``LibraryModel``.
private struct LibraryPickerContent: View {
  @State var library: LibraryModel
  let onUpload: () -> Void
  let onPick: ([FileRecord]) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var selected: [FileRecord] = []
  @State private var query = ""

  private var stored: [FileRecord] { library.files.filter { $0.location != nil } }

  private var filtered: [FileRecord] {
    let search = SearchQuery(query)
    guard !search.isEmpty else { return stored }
    return stored.filter { search.matches($0.filename) }
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Button {
            dismiss()
            onUpload()
          } label: {
            Label("Upload files", systemImage: "arrow.up.to.line")
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, 12)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          Divider()
          Text("Recent").font(.headline)
          grid
        }
        .padding(.horizontal, 20)
      }
      .navigationTitle("Add files")
      .sheetPage()
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .searchable(text: $query, prompt: "Search library")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button { dismiss() } label: { Image(systemName: "xmark") }
            .accessibilityLabel("Close")
        }
        if !selected.isEmpty {
          ToolbarItem(placement: .confirmationAction) {
            Button("Add \(selected.count)") {
              onPick(selected)
              dismiss()
            }
            .fontWeight(.semibold)
          }
        }
      }
    }
    .task { await library.run() }
  }

  @ViewBuilder private var grid: some View {
    if !library.isSynced && stored.isEmpty {
      ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
    } else if filtered.isEmpty {
      Text("Nothing here yet.")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    } else {
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
        ForEach(filtered) { item in tile(item) }
      }
    }
  }

  private func tile(_ item: FileRecord) -> some View {
    let isSelected = selected.contains { $0.id == item.id }
    return Button {
      if isSelected { selected.removeAll { $0.id == item.id } } else { selected.append(item) }
    } label: {
      ZStack(alignment: .topTrailing) {
        Color.clear
          .aspectRatio(1, contentMode: .fit)
          .overlay {
            if item.isImage {
              AttachmentImageView(file: item.file, maxPixels: 500)
            } else {
              VStack(spacing: 8) {
                Image(systemName: item.libraryIcon).font(.title2).foregroundStyle(.secondary)
                Text(item.filename).font(.caption).lineLimit(2).multilineTextAlignment(.center)
              }
              .padding(12)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .alightSurface(.raised)
            }
          }
          .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
              .strokeBorder(
                isSelected ? Color.alightAccent : Color.secondary.opacity(0.15), lineWidth: isSelected ? 3 : 1))
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .symbolRenderingMode(.palette)
          .foregroundStyle(
            isSelected ? Color.white : Color.white.opacity(0.9), isSelected ? Color.alightAccent : Color.black.opacity(0.25))
          .padding(8)
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(item.filename)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
