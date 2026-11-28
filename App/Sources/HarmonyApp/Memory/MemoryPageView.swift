import HarmonyClient
import HarmonyCore
import HarmonyUI
import SwiftUI

/// One memory page: its summary and Markdown content, with edit and delete.
struct MemoryPageView: View {
  let model: MemoryModel
  let pageID: String
  @State private var draft = ""
  @State private var editing = false
  /// The text being saved; `.task(id:)` below runs the save for it.
  @State private var saving: String?
  /// Counts delete requests; `.task(id:)` below runs each one.
  @State private var deleteRequests = 0
  @State private var errorText: String?
  @Environment(\.dismiss) private var dismiss

  private var busy: Bool { saving != nil || deleteRequests > 0 }

  /// The page as the model holds it now; `nil` once it is deleted.
  private var page: MemoryPageRecord? { model.pages.first { $0.page == pageID } }

  var body: some View {
    Group {
      if editing {
        TextEditor(text: $draft)
          .font(.system(.callout, design: .monospaced))
          .padding(.horizontal, 12)
          .disabled(busy)
      } else if let page {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            if let errorText {
              Text(errorText).font(.caption).foregroundStyle(.red)
            }
            if !page.summary.isEmpty {
              Text(page.summary).font(.callout).foregroundStyle(.secondary)
            }
            MarkdownTextView(text: page.content)
            Text("[[\(page.page)]]")
              .font(.caption.monospaced())
              .foregroundStyle(.tertiary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(20)
        }
      }
    }
    // A page of the settings stack: the grouped page color every settings
    // page shows (``SheetForm``), though it holds no form of its own.
    #if os(iOS)
      .background(Color(.systemGroupedBackground))
    #endif
    .navigationTitle(page?.title ?? "")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItemGroup(placement: .primaryAction) {
        if editing {
          Button("Cancel", systemImage: "xmark", role: .cancel) { editing = false }.disabled(busy)
          Button("Save", systemImage: "checkmark", role: .confirm) { saving = draft }.disabled(busy)
        } else {
          Button("Edit") {
            draft = page?.content ?? ""
            editing = true
          }
          .disabled(page == nil)
          Button(role: .destructive) {
            deleteRequests += 1
          } label: {
            Image(systemName: "trash")
          }
        }
      }
    }
    .task(id: saving) {
      guard let text = saving, let page else { return }
      errorText = nil
      if await model.save(content: text, of: page) {
        editing = false
      } else if !Task.isCancelled {
        errorText = "Couldn't save this page."
      }
      saving = nil
    }
    .task(id: deleteRequests) {
      guard deleteRequests > 0, let page else { return }
      if await model.delete(page) {
        dismiss()
      } else if !Task.isCancelled {
        errorText = "Couldn't delete this page."
        deleteRequests = 0
      }
    }
  }
}
