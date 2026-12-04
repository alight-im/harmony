import Foundation
import HarmonyClient
import HarmonyCore
import AlightUIOutsiderUI
import SwiftUI

/// Settings, Code Review: the one to five reviewer models, the final review
/// model, the Work folder review sessions run in, and the version control
/// systems the account can review (docs/REVIEW.md, Settings).
struct CodeReviewSettingsView: View {
  @Environment(AppModel.self) private var app
  @State private var model: ReviewSettingsModel?
  @State private var reviewers: [ReviewerChoice] = []
  @State private var judge: ReviewerChoice?
  @State private var folder: String?
  @State private var saveRequest: UUID?
  @State private var loaded = false

  var body: some View {
    let groups = SettingsModelOptions.groups(
      providers: app.catalog.providers, saved: reviewers.map(\.model) + [judge?.model])
    AlightSettingsPage {
      Section {
        ForEach(reviewers.indices, id: \.self) { index in
          ReviewerChoiceRow(title: "Reviewer \(index + 1)", choice: reviewerBinding(index), groups: groups)
            .swipeActions {
              if reviewers.count > ReviewSettingsRecord.reviewerCounts.lowerBound {
                Button("Remove", role: .destructive) { change { reviewers.remove(at: index) } }
              }
            }
        }
        if reviewers.count < ReviewSettingsRecord.reviewerCounts.upperBound, let first = reviewers.first {
          Button("Add reviewer", systemImage: "plus") { change { reviewers.append(first) } }
        }
      } header: {
        Text("Reviewers")
      } footer: {
        Text("Each reviewer reviews the change on its own, in a Work session of its own. One to five; a model may review twice.")
      }

      Section {
        if let judge {
          ReviewerChoiceRow(
            title: "Final review", choice: Binding(get: { judge }, set: { value in change { self.judge = value } }),
            groups: groups)
        }
      } footer: {
        Text("Reads every review, checks each finding against the code and decides: approve or request changes.")
      }

      Section {
        Picker("Work folder", selection: Binding(get: { folder ?? "" }, set: { value in change { folder = value.isEmpty ? nil : value } })) {
          Text("None").tag("")
          ForEach(app.workFolders.folders.filter { $0.device != nil }) { workFolder in
            Text(workFolder.path).tag(workFolder.folder)
          }
        }
      } footer: {
        Text("Review sessions run in this folder. The version control command line (cairn, gh, git) must be signed in on its computer.")
      }

      Section("Version control") {
        if let systems = model?.systems, !systems.isEmpty {
          ForEach(systems) { system in
            LabeledContent(system.name, value: system.appName)
          }
        } else {
          Text("No enabled App adapts a version control system.").foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle("Code Review")
    .task {
      let model = ReviewSettingsModel(connection: app.connection)
      self.model = model
      await model.run()
    }
    .onChange(of: model?.settings, initial: true) { _, settings in load(settings) }
    .onChange(of: app.preferences.preferences?.homeModel, initial: true) { _, _ in load(model?.settings) }
    .task(id: saveRequest) {
      guard saveRequest != nil, let model, let judge, !reviewers.isEmpty else { return }
      await model.save(
        reviewers: reviewers, judge: judge, folder: folder, at: Int64(Date().timeIntervalSince1970 * 1_000))
    }
  }

  /// Shows the saved settings, or the defaults before any are saved; never
  /// over the person's unsaved edits.
  private func load(_ settings: ReviewSettingsRecord?) {
    guard !loaded || settings != nil else { return }
    let owner = settings?.owner ?? ""
    guard let shown = settings ?? ReviewSettingsRecord.defaults(owner: owner, preferences: app.preferences.preferences)
    else { return }
    reviewers = shown.reviewers
    judge = shown.judge
    folder = shown.folder
    loaded = true
  }

  /// Applies an edit and saves the settings.
  private func change(_ edit: () -> Void) {
    edit()
    saveRequest = UUID()
  }

  private func reviewerBinding(_ index: Int) -> Binding<ReviewerChoice> {
    Binding(
      get: { reviewers.indices.contains(index) ? reviewers[index] : reviewers[0] },
      set: { value in change { if reviewers.indices.contains(index) { reviewers[index] = value } } })
  }
}

/// One reviewer: its model and its effort.
private struct ReviewerChoiceRow: View {
  @Environment(AppModel.self) private var app
  let title: String
  @Binding var choice: ReviewerChoice
  let groups: [SettingsModelGroup]

  var body: some View {
    Picker(title, selection: Binding(
      get: { SettingsModelOptions.key(choice.model) },
      set: { key in
        guard let route = SettingsModelOptions.route(forKey: key, in: groups) else { return }
        choice = ReviewerChoice(model: route, thinking: EffortLabel.kept(choice.thinking, offered: efforts(route)))
      }
    )) {
      ForEach(groups) { group in
        Section(group.name) {
          ForEach(group.options) { option in Text(option.label).tag(option.id) }
        }
      }
    }
    let offered = efforts(choice.model)
    if !offered.isEmpty {
      Picker("Effort", selection: Binding(
        get: { choice.thinking ?? "" },
        set: { choice = ReviewerChoice(model: choice.model, thinking: $0.isEmpty ? nil : $0) }
      )) {
        Text(EffortLabel.label(nil)).tag("")
        ForEach(offered, id: \.self) { effort in Text(EffortLabel.label(effort)).tag(effort) }
      }
    }
  }

  private func efforts(_ route: ModelRoute) -> [String] {
    app.catalog.providers.first { $0.provider == route.provider }?.models
      .first { $0.model == route.model }?.reasoningEfforts ?? []
  }
}
