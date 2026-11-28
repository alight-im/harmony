import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// The Memory page: view and edit Harmony's memory profile, see its pages and
/// the edit history, and export the profile.
///
/// The profile is Harmony's to write; the screen only reads it.
struct MemoryScreen: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar

  var body: some View {
    NavigationStack {
      MemoryContent(model: app.memory)
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          if Platform.isTouchDevice {
            ToolbarItem(placement: .navigation) {
              Button { openSidebar() } label: { SidebarGlyph().reportsToolbarButtonRow() }
                .accessibilityLabel("Open sidebar")
            }
          }
        }
    }
  }
}

/// The memory form, built around one ``MemoryModel``.
struct MemoryContent: View {
  @State private var model: MemoryModel

  /// Whether the whole profile is showing in a sheet.
  @State private var readingProfile = false
  @State private var showingAllPages = false
  @State private var exportHistory = false
  /// Pages swiped away; `.task(id:)` below deletes them.
  @State private var deletingPages: [MemoryPageRecord] = []

  init(model: MemoryModel) {
    _model = State(initialValue: model)
  }

  private var loading: Bool { !model.isSynced && model.profile == nil && model.memories.isEmpty }

  var body: some View {
    Form {
      if model.failure != nil {
        Section {
          Text("Couldn't load your memory.").font(.harmonyDetail).foregroundStyle(.red)
          Button("Retry") { model.dismissFailure() }
        }
      }

      documentSection
      if !loading {
        Section {
          NavigationLink {
            MemoryHistoryView(model: model)
          } label: {
            Label("Edit history", systemImage: "clock.arrow.circlepath")
          }
        } footer: {
          Text("Every change Harmony and you make to the profile and pages.")
        }
        MemoryPagesSection(model: model, deleting: $deletingPages, showingAll: $showingAllPages)
      }
      exportSection
    }
    .sheet(isPresented: $readingProfile) {
      RenderedMarkdownSheet(title: "Profile", text: model.document)
    }
    .sheet(isPresented: $showingAllPages) {
      MemoryPagesSheet(model: model)
    }
    .task(id: deletingPages.map(\.id)) {
      let targets = deletingPages
      for target in targets {
        await model.delete(target)
      }
      if !targets.isEmpty { deletingPages = [] }
    }
    .navigationTitle("Memory")
  }

  // MARK: - Document

  @ViewBuilder
  private var documentSection: some View {
    Section {
      // The app keeps memory synced, so only the very first launch is ever
      // without it; that shows nothing instead of a loading row.
      if loading {
        EmptyView()
      } else if model.document.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        Text("No profile yet. Harmony builds it as it learns about you.")
          .font(.harmonyValue)
          .foregroundStyle(.secondary)
      } else {
        ClampedContent(onMore: { readingProfile = true }) {
          MarkdownTextView(text: model.document)
        }
        .listRowInsets(EdgeInsets())
      }
    } header: {
      Text("Profile")
    } footer: {
      if let label = timestampLabel {
        Text(label)
      } else {
        Text("A single profile Harmony uses in every conversation.")
      }
    }
  }

  private var timestampLabel: String? {
    if let manualEdited = model.profile?.manualEdited { return "Hand-edited \(formatWhen(manualEdited))" }
    if let updated = model.profile?.updated { return "Updated \(formatWhen(updated))" }
    return nil
  }

  // MARK: - Export

  /// The profile and pages, and the history when asked for, as a zip.
  @ViewBuilder
  private var exportSection: some View {
    if !loading {
      Section {
        Toggle("Include edit history", isOn: $exportHistory)
        ShareLink(
          item: MemoryExport(document: model.document, pages: model.pages, history: exportHistory ? model.history : nil),
          preview: SharePreview("Harmony Memory")
        ) {
          Label("Export", systemImage: "square.and.arrow.up")
        }
      } header: {
        Text("Export")
      } footer: {
        Text("A zip of the profile and every page as Markdown.")
      }
    }
  }
}

/// Absolute date/time label for a ms-epoch timestamp.
func formatWhen(_ milliseconds: Int64) -> String {
  guard milliseconds > 0 else { return "" }
  return Date(milliseconds: milliseconds).formatted(date: .abbreviated, time: .shortened)
}
