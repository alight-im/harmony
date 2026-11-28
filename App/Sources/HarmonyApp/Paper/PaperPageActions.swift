import Foundation
import HarmonyCore
import SwiftUI

/// A change to one page asked for from a menu: renaming it, changing its
/// icon, moving it or deleting it (PAPER.md, Home; A page).
struct PaperPageAction: Identifiable {
  enum Kind { case rename, icon, move, delete }

  var kind: Kind
  var page: PageRecord
  var id: String { "\(kind)-\(page.page)" }
}

extension View {
  /// Presents the UI of `action`: an alert to rename, the icon picker, the
  /// page picker to move, a confirmation to delete. Edits to the page open
  /// in `document` go through it, so they never race its unsaved edits.
  func paperPageActions(
    _ action: Binding<PaperPageAction?>, library: PaperLibrary, document: PaperDocument? = nil,
    onDeleted: @escaping (String) -> Void = { _ in }
  ) -> some View {
    modifier(PaperPageActionsModifier(action: action, library: library, document: document, onDeleted: onDeleted))
  }
}

private struct PaperPageActionsModifier: ViewModifier {
  @Binding var action: PaperPageAction?
  let library: PaperLibrary
  let document: PaperDocument?
  let onDeleted: (String) -> Void
  @State private var newTitle = ""

  func body(content: Content) -> some View {
    content
      .alert("Rename Page", isPresented: isPresented(.rename)) {
        TextField("Title", text: $newTitle)
        Button("Cancel", role: .cancel) {}
        Button("Rename") { rename() }
      }
      .sheet(isPresented: isPresented(.icon)) {
        if let page = action?.page {
          PaperIconPicker(current: page.icon) { icon in setIcon(icon, of: page) }
        }
      }
      .sheet(isPresented: isPresented(.move)) {
        if let page = action?.page {
          PaperPagePicker(purpose: .move(page.page), library: library) { parent in move(page, inside: parent?.page) }
        }
      }
      .confirmationDialog(
        deleteTitle, isPresented: isPresented(.delete), titleVisibility: .visible
      ) {
        Button("Delete", role: .destructive) { delete() }
      } message: {
        Text("Its pages inside are kept and move to the top.")
      }
      .onChange(of: action?.id) {
        if action?.kind == .rename { newTitle = action?.page.title ?? "" }
      }
  }

  private var deleteTitle: String { "Delete \"\(action?.page.title ?? "")\"?" }

  private func isPresented(_ kind: PaperPageAction.Kind) -> Binding<Bool> {
    Binding(
      get: { action?.kind == kind },
      set: { if !$0, action?.kind == kind { action = nil } })
  }

  private func isOpen(_ page: PageRecord) -> Bool { document?.pageID == page.page }

  private func rename() {
    guard let page = action?.page else { return }
    let title = newTitle
    if isOpen(page), let document {
      document.setTitle(title.isEmpty ? "Untitled" : title)
    } else {
      Task { await library.rename(page, to: title) }
    }
  }

  private func setIcon(_ icon: String?, of page: PageRecord) {
    if isOpen(page), let document {
      document.setIcon(icon)
    } else {
      Task { await library.setIcon(page, to: icon) }
    }
  }

  private func move(_ page: PageRecord, inside parent: String?) {
    if isOpen(page), let document {
      guard let place = library.place(for: page.page, inside: parent) else { return }
      document.setPlace(parent: place.parent, order: place.order)
    } else {
      Task { await library.move(page.page, inside: parent) }
    }
  }

  private func delete() {
    guard let page = action?.page else { return }
    onDeleted(page.page)
    Task { await library.delete(page) }
  }
}
