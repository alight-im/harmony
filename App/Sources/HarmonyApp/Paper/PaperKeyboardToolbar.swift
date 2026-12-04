import AlightUIOutsiderUI
import Foundation
import HarmonyCore
import SwiftUI

/// The two groups share the editor's live selection. Media is owned by the
/// page so moving focus into a system picker doesn't dismiss the picker.
struct PaperKeyboardToolbar: View {
  let document: PaperDocument
  let onAskAI: () -> Void
  let onMenu: (PaperBlockMenuRequest) -> Void
  let onLink: () -> Void
  let onMention: () -> Void
  let onOpenPage: (String) -> Void
  let onMedia: (PaperMediaAction) -> Void
  #if os(iOS)
    @State private var dictation = ComposerDictation()
  #endif

  private var line: String? { document.focusedLineID }
  private var current: PageBlockKind? { document.lines.first { $0.id == line }?.kind }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      groups(size: 44)
      groups(size: 38)
      ScrollView(.horizontal) { groups(size: 44) }.scrollIndicators(.hidden)
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(.horizontal, 12)
    .padding(.bottom, 8)
    .background {
      Color.clear.contentShape(Rectangle()).onTapGesture {
        document.isTitleFocused = false
        document.endEditing()
      }
    }
    #if os(iOS)
      .onChange(of: line) { _, _ in stopListening() }
      .onDisappear { stopListening() }
      .errorBanner(dictation.failure)
    #endif
  }

  private func groups(size: CGFloat) -> some View {
    HStack(spacing: 8) {
      HStack(spacing: 0) {
        Button(action: onAskAI) { glyph("sparkles", "Ask AI", size) }
        #if os(iOS)
          Button(action: listen) {
            glyph(dictation.isListening ? "stop.fill" : "mic", dictation.isListening ? "Stop dictation" : "Dictate", size)
          }
        #endif
      }
      .padding(.horizontal, 4)
      .alightSurface(.glass, in: Capsule())
      .shadow(color: .black.opacity(0.10), radius: 16, y: 4)
      Spacer(minLength: 0)
      HStack(spacing: 0) {
        Menu { formatting } label: { glyph("textformat", "Format", size) }
        Menu {
          kind(.todo, "Checklist")
          kind(.bulleted, "Bullet list")
          kind(.numbered, "Numbered list")
        } label: { glyph("list.bullet", "Lists", size) }
        Button { onMedia(.image) } label: { glyph("photo.on.rectangle.angled", "Image", size) }
        Button { turn(current == .todo ? .text : .todo) } label: { glyph("checklist", "Checklist", size) }
        Menu { additions } label: { glyph("plus", "Insert", size) }
      }
      .padding(.horizontal, 4)
      .alightSurface(.glass, in: Capsule())
      .shadow(color: .black.opacity(0.10), radius: 16, y: 4)
    }
    .buttonStyle(.plain)
    .tint(.primary)
    .menuOrder(.fixed)
  }

  private func glyph(_ symbol: String, _ label: String, _ size: CGFloat) -> some View {
    Image(systemName: symbol)
      .font(.title3.weight(.medium))
      .frame(width: size, height: 46)
      .contentShape(Rectangle())
      .accessibilityLabel(label)
  }

  @ViewBuilder private var formatting: some View {
    Section { style(.bold); style(.italic) }
    Section {
      kind(.heading1, "Title")
      kind(.heading2, "Heading")
      kind(.heading3, "Subheading")
      kind(.heading4, "Heading 4")
      kind(.text, "Body")
    }
    Section {
      style(.strikethrough)
      style(.code)
      style(.underline)
      style(.math)
      Button("Link", systemImage: "link", action: onLink).disabled(line == nil)
    }
  }

  private func style(_ style: PaperTextStyle) -> some View {
    Toggle(style.title, isOn: Binding(
      get: { document.selectionStyles.contains(style) },
      set: { _ in document.activeEditor?.apply(style) }))
      .disabled(line == nil)
  }

  private func kind(_ kind: PageBlockKind, _ label: String) -> some View {
    Toggle(label, isOn: Binding(get: { current == kind }, set: { _ in turn(kind) }))
  }

  private func turn(_ kind: PageBlockKind) {
    document.place(kind, at: line, turning: line != nil)
  }

  @ViewBuilder private var additions: some View {
    Section {
      Button("Image", systemImage: "photo.on.rectangle.angled") { onMedia(.image) }
      Button("Sketch", systemImage: "pencil.tip.crop.circle") { onMedia(.sketch) }
    }
    Section("Generate") {
      Button("Visualize", systemImage: "square.grid.2x2") { onMedia(.visualize) }
    }
    Section("Create") { add(.page) }
    Section("Media") {
      Button("Video", systemImage: "video") { onMedia(.video) }
      Button("Audio", systemImage: "music.note") { onMedia(.audio) }
      Button("File", systemImage: "paperclip") { onMedia(.file) }
    }
    Section("Basic") {
      ForEach(PageBlockKind.paperMenuOrder.filter { $0 != .page }, id: \.self) { add($0) }
    }
    if let line {
      Section {
        Button("Mention a page", systemImage: "at", action: onMention)
        if let page = document.mentionUnderCursor {
          Button("Open mention", systemImage: "arrow.up.forward.square") { onOpenPage(page) }
        }
        Button("Turn into", systemImage: "arrow.triangle.2.circlepath") {
          onMenu(PaperBlockMenuRequest(lineID: line, mode: .turnInto))
        }
        Button("Indent", systemImage: "increase.indent") { document.indent([line]) }
        Button("Outdent", systemImage: "decrease.indent") { document.outdent([line]) }
      }
    }
  }

  private func add(_ kind: PageBlockKind) -> some View {
    Button(kind.paperTitle, systemImage: kind.paperSymbol) {
      let target = line
      Task { await document.choose(kind, at: target, turning: false) }
    }
  }

  #if os(iOS)
    private func stopListening() {
      if dictation.isListening { dictation.stop() }
    }

    private func listen() {
      if dictation.isListening { stopListening(); return }
      let target = line ?? document.place(.text, at: nil, turning: false)
      guard let index = document.index(of: target) else { return }
      let initial = document.lines[index].text
      Task {
        var previous = initial
        await dictation.start(after: initial) { transcript in
          guard let i = document.index(of: target), document.lines[i].text == previous else {
            stopListening()
            return
          }
          document.updateText(target, markdown: transcript)
          previous = transcript
        }
      }
    }
  #endif
}
