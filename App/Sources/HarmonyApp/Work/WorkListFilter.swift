import HarmonyCore

/// How the Work list orders its conversations.
enum WorkListSort: String, CaseIterable, Identifiable {
  /// The most recently updated first.
  case recentActivity
  /// The most recently created first.
  case created

  var id: Self { self }

  var title: String {
    switch self {
    case .recentActivity: "Recent Activity"
    case .created: "Created"
    }
  }

  var systemImage: String {
    switch self {
    case .recentActivity: "clock"
    case .created: "calendar"
    }
  }
}

/// Which conversations the Work list shows, by their state.
enum WorkListScope: String, CaseIterable, Identifiable {
  case all
  case pinned
  /// A reply is queued or being written.
  case running
  /// The last reply failed and waits for the person.
  case needsAttention
  /// A finished reply the person has not opened.
  case unread

  var id: Self { self }

  var title: String {
    switch self {
    case .all: "All Conversations"
    case .pinned: "Pinned"
    case .running: "Running Now"
    case .needsAttention: "Needs Attention"
    case .unread: "Unread"
    }
  }

  var systemImage: String {
    switch self {
    case .all: "tray.full"
    case .pinned: "pin"
    case .running: "progress.indicator"
    case .needsAttention: "exclamationmark.triangle"
    case .unread: "circle.fill"
    }
  }

  func includes(_ conversation: ConversationRecord) -> Bool {
    switch self {
    case .all: true
    case .pinned: conversation.pinned != nil
    case .running: conversation.runState != .idle
    case .needsAttention: conversation.failure != nil
    case .unread: conversation.unread
    }
  }
}

/// What the Work list groups its conversations by.
enum WorkListGrouping: String, CaseIterable, Identifiable {
  /// Pinned, then the rest.
  case none
  case machine
  case folder

  var id: Self { self }

  var title: String {
    switch self {
    case .none: "Pinned and Recent"
    case .machine: "Machine"
    case .folder: "Folder"
    }
  }
}

/// The kinds of Work conversation the list tells apart.
enum WorkConversationType: String, CaseIterable, Identifiable {
  /// Started as Work.
  case work
  /// A code review's session (docs/REVIEW.md, Review sessions).
  case review
  /// A chat that switched to Work (docs/DATA.md, Where a conversation works).
  case switchedFromChat

  var id: Self { self }

  init(_ conversation: ConversationRecord) {
    if conversation.isReviewSession {
      self = .review
    } else if conversation.upgrade != nil {
      self = .switchedFromChat
    } else {
      self = .work
    }
  }

  var title: String {
    switch self {
    case .work: "Work"
    case .review: "Reviews"
    case .switchedFromChat: "Switched from Chat"
    }
  }

  var systemImage: String {
    switch self {
    case .work: "hammer"
    case .review: "checklist"
    case .switchedFromChat: "arrow.triangle.branch"
    }
  }
}

/// The Work list's sort, filters and view options, all from what the
/// conversations' rows already hold.
struct WorkListFilter: Equatable {
  var sort = WorkListSort.recentActivity
  var scope = WorkListScope.all
  /// The machines left out, by ``machine(of:)``; new computers show.
  var hiddenMachines: Set<String> = []
  /// The folders left out, by ``folder(of:)``; new folders show.
  var hiddenFolders: Set<String> = []
  /// Reviews are hidden until the person shows them (docs/REVIEW.md).
  var shownTypes: Set<WorkConversationType> = [.work, .switchedFromChat]
  var showsArchived = false
  var grouping = WorkListGrouping.none
  var compactRows = false

  /// The machine key of a conversation on Cloud.
  static let cloudMachine = "cloud"

  /// The computer `conversation` works on, or ``cloudMachine``.
  static func machine(of conversation: ConversationRecord) -> String {
    conversation.device ?? cloudMachine
  }

  /// The folder `conversation` works in; empty for none.
  static func folder(of conversation: ConversationRecord) -> String {
    conversation.folder ?? ""
  }

  /// Whether anything leaves conversations out, for the filled button.
  var narrowsList: Bool {
    scope != .all || !hiddenMachines.isEmpty || !hiddenFolders.isEmpty
      || shownTypes != WorkListFilter().shownTypes
  }

  func includes(_ conversation: ConversationRecord) -> Bool {
    (showsArchived || conversation.archived == nil)
      && scope.includes(conversation)
      && !hiddenMachines.contains(Self.machine(of: conversation))
      && !hiddenFolders.contains(Self.folder(of: conversation))
      && shownTypes.contains(WorkConversationType(conversation))
  }

  func sorted(_ conversations: [ConversationRecord]) -> [ConversationRecord] {
    switch sort {
    case .recentActivity: conversations.sorted { $0.updated > $1.updated }
    case .created: conversations.sorted { $0.created > $1.created }
    }
  }
}
