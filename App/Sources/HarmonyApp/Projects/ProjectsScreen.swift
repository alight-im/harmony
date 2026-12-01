import HarmonyClient
import HarmonyCore
import SwiftUI

/// The Projects page: every project, newest first, with search and a toolbar
/// button that starts a new one. A system `List` under a large navigation
/// title; a project opens its own page on this screen's stack.
struct ProjectsScreen: View {
  @Environment(AppModel.self) private var app
  @State private var isNewProjectSheetPresented = false
  @State private var searchText = ""

  var body: some View {
    NavigationStack {
      List {
        ForEach(filteredProjects) { project in
          NavigationLink {
            ProjectDetailView(project: project)
          } label: {
            ProjectRowView(project: project)
          }
        }
      }
      .listStyle(.plain)
      .overlay { emptyState }
      .navigationTitle("Projects")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
      #endif
      .pageSidebarToolbar()
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            isNewProjectSheetPresented = true
          } label: {
            Label("New Project", systemImage: "plus")
          }
        }
      }
      .harmonyPageSearchable(text: $searchText, prompt: "Search projects")
    }
    .sheet(isPresented: $isNewProjectSheetPresented) {
      NewProjectSheet()
    }
  }

  @ViewBuilder
  private var emptyState: some View {
    if !app.list.isSynced && app.list.projects.isEmpty {
      ProgressView("Loading projects")
    } else if app.list.projects.isEmpty {
      ContentUnavailableView(
        "No Projects", systemImage: "folder",
        description: Text("Create a project to organize goal-specific conversations."))
    } else if filteredProjects.isEmpty {
      ContentUnavailableView.search(text: searchText)
    }
  }

  private var filteredProjects: [ProjectRecord] {
    let query = SearchQuery(searchText)
    let projects = app.list.projects
    guard !query.isEmpty else { return projects }
    return projects.filter { query.matches($0.title, $0.description) }
  }
}
