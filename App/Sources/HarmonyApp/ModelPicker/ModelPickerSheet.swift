import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// The model picker: the account's favorites in one card, then Effort and
/// More models each in their own, under a close button and the title.
///
/// The sheet is as tall as its content: a few favorites give a short sheet,
/// and with none a placeholder holds it at about half the screen. Opening
/// More models raises it to full height. A plain system `List`, so rows,
/// separators and backgrounds are the system's own.
struct ModelPickerSheet: View {
  let model: ConversationModel
  /// The height the list needs, navigation bar and bottom safe area
  /// included. Kept by the chip, so the next opening starts at it instead of
  /// jumping there after it appears.
  @Binding var contentHeight: CGFloat?
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  @Environment(\.submitFavorite) private var submitFavorite
  @State private var editTarget: ModelEditTarget?
  @State private var detent: PresentationDetent
  @State private var showingMoreModels = false
  /// Whether the picker's own page is on screen, not a page pushed on it.
  @State private var rootShown = false

  init(model: ConversationModel, contentHeight: Binding<CGFloat?>) {
    self.model = model
    _contentHeight = contentHeight
    _detent = State(initialValue: contentHeight.wrappedValue.map { .height($0) } ?? .medium)
  }

  private var choice: ModelChoice { ModelChoice(conversation: model, app: app) }

  var body: some View {
    NavigationStack {
      SheetList {
        if model.conversation == nil {
          Section {
            modeRow(.chat, title: "Chat", systemImage: "bubble.left")
            modeRow(.work, title: "Work", systemImage: "chevron.left.forwardslash.chevron.right")
          } header: {
            Text("Mode")
          }
        }
        Section {
          if app.preferences.favorites.isEmpty {
            emptyState
          } else {
            favorites
          }
        }
        if choice.variants.count > 1 {
          Section {
            NavigationLink {
              EffortPickerView(model: model)
            } label: {
              LabeledContent("Effort", value: choice.effectiveLevel.displayName)
            }
          }
        }
        Section {
          Button {
            // Full height first, then the page: a list pushed while the
            // sheet grows keeps the old height and shows cut in half.
            withAnimation {
              detent = .large
            } completion: {
              showingMoreModels = true
            }
          } label: {
            HStack {
              Text("More models").foregroundStyle(.primary)
              Spacer(minLength: 8)
              Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
          }
          .tint(.primary)
        }
      }
      #if os(iOS)
        .listSectionSpacing(.compact)
      #endif
      // Content plus the navigation bar only. The bottom content inset
      // depends on the detent itself, so measuring it would feed each new
      // height back into the next and keep the sheet re-snapping; and a
      // height detent already leaves out the bottom safe area.
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        (geometry.contentSize.height + geometry.contentInsets.top).rounded()
      } action: { _, height in
        // Only while this page shows and rests: a pushed page, or the pop
        // back from one, lays the list out in another sheet height.
        guard rootShown, !showingMoreModels, height > 0 else { return }
        if contentHeight.map({ abs($0 - height) > 1 }) ?? true {
          contentHeight = height
          detent = .height(height)
        }
      }
      .onAppear {
        rootShown = true
        // Back from a pushed page: the sheet returns to its content size.
        if let contentHeight { detent = .height(contentHeight) }
      }
      .onDisappear { rootShown = false }
      .navigationDestination(isPresented: $showingMoreModels) {
        MoreModelsView(model: model, onDone: { dismiss() })
      }
      .navigationTitle("Select model")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close", systemImage: "xmark") { dismiss() }
        }
      }
    }
    .presentationDetents(detents, selection: $detent)
    .sheet(item: $editTarget) { target in
      ModelDetailSheet(model: model, target: target, onDismiss: { dismiss() })
    }
  }

  /// The content's own height, and full height for More models.
  private var detents: Set<PresentationDetent> {
    var detents: Set<PresentationDetent> = [.large, .medium]
    if let contentHeight { detents.insert(.height(contentHeight)) }
    return detents
  }


  /// One conversation-kind choice for a new chat. On touch devices the
  /// kinds live in their own tabs, so choosing Work moves to Codex's real
  /// composer rather than pretending AlightBot can become a work surface.
  private func modeRow(_ kind: ConversationKind, title: String, systemImage: String) -> some View {
    Button { choose(kind) } label: {
      HStack(spacing: 12) {
        Label(title, systemImage: systemImage)
          .foregroundStyle(.primary)
        Spacer(minLength: 8)
        if app.newChatKind == kind {
          Image(systemName: "checkmark")
            .font(.body.weight(.semibold))
            .foregroundStyle(.tint)
            .accessibilityLabel("Selected")
        }
      }
      .contentShape(Rectangle())
    }
    .tint(.primary)
    .accessibilityLabel("New conversation kind: \(title)")
  }

  /// Chooses the kind the next conversation is, preserving Harmony's real
  /// Chat/Work separation. On the Mac the same new-chat surface changes
  /// kind; on touch, Work belongs to the Work list’s composer.
  private func choose(_ kind: ConversationKind) {
    app.newChatKind = kind
    model.newKind = kind
    app.mode = kind == .work ? .work : .chat
    if Platform.isTouchDevice {
      if kind == .work {
        app.startNewConversation()
      } else {
        if app.route != .home { app.startNewConversation() }
      }
    }
    dismiss()
  }

  /// Holds an empty picker at about half the screen.
  private var emptyState: some View {
    ContentUnavailableView(
      "No Favorites Yet", systemImage: "star",
      description: Text("Open More models and add the ones you use."))
      .frame(minHeight: 220)
  }

  private var favorites: some View {
    ForEach(app.preferences.favorites, id: \.self) { favorite in
      Button {
        choice.select(favorite.route, thinking: favorite.thinking)
        dismiss()
      } label: {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 2) {
            Text(app.catalog.prettyName(for: favorite.route))
              .foregroundStyle(.primary)
            Text(favoriteDetail(favorite))
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          Spacer(minLength: 8)
          if choice.selection.route?.v2 == favorite.route.v2 {
            Image(systemName: "checkmark")
              .font(.body.weight(.semibold))
              .foregroundStyle(.tint)
              .accessibilityLabel("Selected")
          }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
      }
      .tint(.primary)
      .contextMenu {
        Button {
          editTarget = ModelEditTarget(
            route: favorite.route,
            model: app.catalog.model(for: favorite.route)
              ?? CatalogModel(model: favorite.route.model, displayName: app.catalog.prettyName(for: favorite.route)),
            existing: favorite)
        } label: {
          Label("Edit Favorite", systemImage: "star")
        }
        Button(role: .destructive) {
          submitFavorite(FavoriteAction(.remove(favorite.route)))
        } label: {
          Label("Remove from Favorites", systemImage: "trash")
        }
      }
    }
  }

  /// The favorite's own subtitle when it has one, else its thinking level.
  private func favoriteDetail(_ favorite: FavoriteModel) -> String {
    if let subtitle = favorite.subtitle, !subtitle.isEmpty { return subtitle }
    return ThinkingLevel(favorite.thinking ?? "instant").displayName
  }
}
