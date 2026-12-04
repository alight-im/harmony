import AlightUIOutsiderUI
import HarmonyClient
import HarmonyCore
import SwiftUI

#if os(iOS)
  import UIKit
#endif

/// Images: pick a trending style or a template, or describe an image, and it
/// starts a chat asking for that image.
struct ImagesScreen: View {
  @Environment(AppModel.self) private var app
  /// The chat the request starts, made once when the page appears.
  @State private var model: ConversationModel?

  var body: some View {
    Group {
      if let model {
        ImagesContent(model: model)
      } else {
        Color.alightPage
      }
    }
    .onAppear {
      if model == nil {
        model = ConversationModel(id: app.minter.id(), connection: app.connection, files: app.files, minter: app.minter)
      }
    }
  }
}

/// The Images page, built around the new conversation its prompt starts.
private struct ImagesContent: View {
  @Environment(AppModel.self) private var app
  @Environment(\.openSidebar) private var openSidebar
  let model: ConversationModel

  enum Tab: String, CaseIterable, Identifiable {
    case trending = "Trending"
    case templates = "Templates"
    var id: String { rawValue }
  }

  @State private var tab = Tab.trending
  @State private var prompt = ""
  @State private var editorProxy = ComposerEditorProxy()
  /// The request being sent; `.task(id:)` below runs the send for it.
  @State private var sending: String?
  @State private var keyboardHeight: CGFloat = 0
  @State private var spaceBelowPage: CGFloat = 0
  /// The keyboard height kept while the keyboard is held, so the composer
  /// does not move.
  @State private var heldKeyboardHeight: CGFloat?
  @Environment(\.isKeyboardHeld) private var isKeyboardHeld
  @Environment(\.popMoreDestination) private var popMoreDestination
  @State private var errorMessage: String?
  @Namespace private var tabPill
  @Environment(DockedComposerMetrics.self) private var composerMetrics

  private var templates: [ImageTemplate] {
    tab == .trending ? ImageTemplate.trending : ImageTemplate.templates
  }

  private var canSend: Bool {
    !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && sending == nil
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        tabs
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)],
          spacing: 18
        ) {
          ForEach(templates) { template in
            Button {
              prompt = template.prompt
              editorProxy.focus()
            } label: {
              ImageTemplateCard(template: template)
            }
            .buttonStyle(.plain)
          }
        }
      }
      .padding(.horizontal, 18)
      .padding(.top, topInset + 64)
    }
    .scrollDismissesKeyboard(.interactively)
    .scrollIndicators(.hidden)
    .overlay(alignment: .top) { topBar }
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: 6) {
        composer
      }
      // The resting composer clears the tab bar when visible; in modal/sheet
      // presentations (no tab bar) only the safe area or keyboard lifts it.
      .padding(
        .bottom,
        max(
          0,
          max(
            bottomInset + (popMoreDestination == nil ? composerMetrics.tabBarLift : 0),
            heldKeyboardHeight ?? keyboardHeight
          ) - spaceBelowPage
        ) + 8
      )
      .animation(.interactiveSpring, value: heldKeyboardHeight ?? keyboardHeight)
    }
    .onGeometryChange(for: CGFloat.self) { proxy in
      guard let height = composerMetrics.windowHeight else { return 0 }
      return max(0, height - proxy.frame(in: .global).maxY)
    } action: { spaceBelowPage = $0 }
    .onChange(of: isKeyboardHeld, initial: true) { _, held in
      heldKeyboardHeight = held ? keyboardHeight : nil
    }
    .alightSurface(.page)
    .ignoresSafeArea()
    .errorBanner(errorMessage)
    #if os(iOS)
      .task {
        for await note in NotificationCenter.default.notifications(named: UIResponder.keyboardWillShowNotification) {
          if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
            keyboardHeight = frame.height
          }
        }
      }
      .task {
        for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardWillHideNotification) {
          keyboardHeight = 0
        }
      }
    #endif
    .task(id: sending) {
      guard let text = sending else { return }
      errorMessage = nil
      editorProxy.blur()
      if await model.send("Create an image: \(text)") {
        prompt = ""
        // The conversation exists now: show it.
        app.route = .conversation(id: model.id, project: nil)
      } else if !Task.isCancelled {
        errorMessage = model.failure.map { explanation(of: $0) } ?? "Couldn't send the request."
        model.dismissFailure()
      }
      sending = nil
    }
  }

  private var topBar: some View {
    ZStack {
      Text("Images").font(.headline)
      HStack {
        if Platform.isTouchDevice {
          if let popMoreDestination {
            Button { popMoreDestination() } label: {
              Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassCircle()
            .accessibilityLabel("Back to More")
          } else {
            Button { openSidebar() } label: {
              SidebarGlyph()
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .glassCircle()
            .accessibilityLabel("Open sidebar")
          }
        }
        Spacer()
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, topInset - 6)
  }

  private var tabs: some View {
    HStack(spacing: 6) {
      ForEach(Tab.allCases) { item in
        Button {
          withAnimation(.snappy) { tab = item }
        } label: {
          Text(item.rawValue)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(tab == item ? Color.primary : Color.secondary)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .alightSurface {
              if tab == item {
                Capsule()
                  .fill(.alightSurface(.raised))
                  .matchedGeometryEffect(id: "pill", in: tabPill)
              }
            }
        }
        .buttonStyle(.plain)
      }
    }
  }

  private var composer: some View {
    ComposerBar(
      model: model,
      text: $prompt,
      editorProxy: editorProxy,
      canSend: canSend,
      onSend: send,
      onStop: {},
      placeholder: "Describe an image"
    )
    .padding(.horizontal, 8)
    .simultaneousGesture(
      DragGesture(minimumDistance: 12)
        .onEnded { value in
          if value.translation.height > 18 && value.translation.height > abs(value.translation.width) {
            editorProxy.blur()
          }
        }
    )
  }

  private func send() {
    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard canSend else { return }
    sending = trimmed
  }

  private var bottomInset: CGFloat {
    #if os(iOS)
      let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
      return windowScene?.keyWindow?.safeAreaInsets.bottom ?? 0
    #else
      return 0
    #endif
  }

  private var topInset: CGFloat {
    #if os(iOS)
      let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene
      return windowScene?.keyWindow?.safeAreaInsets.top ?? 0
    #else
      return 0
    #endif
  }
}
