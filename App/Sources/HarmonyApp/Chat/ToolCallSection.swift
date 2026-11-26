import SwiftUI

/// A titled section of a tool call's (or a memory change's) text, for a
/// `List`: the title with copy and, for Markdown, render buttons in the
/// header, and the text as the row. `content` replaces the text, such as a
/// web search's sources.
///
/// A system list section, not a painted card: in a sheet, iOS gives its rows
/// the sheet's own background, glass while the sheet is partly up and solid
/// at full height, so the section never stacks a second material on the
/// sheet's glass.
struct ToolCallSection<Content: View>: View {
  var title: String
  var text: String
  var isError = false
  /// A line under the section, such as when a memory edit was made.
  var footer: String?
  @ViewBuilder var content: Content
  @State private var rendering = false
  @State private var copied = false

  var body: some View {
    Section {
      if Content.self == EmptyView.self {
        Text(text)
          .foregroundStyle(isError ? Color.red : .primary)
          .textSelection(.enabled)
          .lineSpacing(2)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        content.frame(maxWidth: .infinity, alignment: .leading)
      }
    } header: {
      header
    } footer: {
      if let footer { Text(footer) }
    }
  }

  private var header: some View {
    HStack(spacing: 18) {
      Text(title)
      Spacer()
      if Content.self == EmptyView.self, MarkdownDetector.looksLikeMarkdown(text) {
        Button("Render", systemImage: "doc.richtext") { rendering = true }
          .labelStyle(.iconOnly)
          .accessibilityLabel("Show \(title.lowercased()) rendered")
      }
      Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "square.on.square") {
        MessageClipboard.copy(text)
        copied = true
      }
      .labelStyle(.iconOnly)
      .contentTransition(.symbolEffect(.replace))
      .task(id: copied) {
        guard copied else { return }
        await Task.sleepUnlessCancelled(for: .seconds(1.5))
        copied = false
      }
    }
    .buttonStyle(.plain)
    .sheet(isPresented: $rendering) {
      RenderedMarkdownSheet(title: title, text: text)
    }
  }
}

extension ToolCallSection where Content == EmptyView {
  init(title: String, text: String, isError: Bool = false, footer: String? = nil) {
    self.init(title: title, text: text, isError: isError, footer: footer) { EmptyView() }
  }
}
