/// The names of Harmony's queries and mutations (docs/DATA.md).
public enum HarmonyQueryName: String, CaseIterable, Sendable {
  case projects = "harmony-projects"
  case conversations = "harmony-conversations"
  case conversationPage = "harmony-conversation-page"
  case conversation = "harmony-conversation"
  case projectItems = "harmony-project-items"
  case messages = "harmony-messages"
  case command = "harmony-command"
  case preferences = "harmony-preferences"
  case models = "harmony-models"
  case artifacts = "harmony-artifacts"
  /// One page of the signed-in user's archived tabs.
  case browserArchive = "harmony-browser-archive"
  case appData = "harmony-app-data"
  case pages = "harmony-pages"
  case files = "harmony-files"
  case workFolders = "harmony-work-folders"
  case memories = "harmony-memories"
  case memoryPages = "harmony-memory-pages"
  case memoryDocument = "harmony-memory-document"
  case memoryHistory = "harmony-memory-history"
  case modelLogins = "harmony-model-logins"
  case modelLoginRequest = "harmony-model-login-request"
  case endpointAddresses = "harmony-endpoint-addresses"
  case modelEndpoints = "harmony-model-endpoints"
  case modelEndpointRequest = "harmony-model-endpoint-request"
  case tunnelDevices = "harmony-tunnel-devices"
  /// The caller's Cloud computer: its sandbox's state and its tunnel.
  case cloud = "harmony-cloud"
  /// A computer's calls that are not done, oldest first.
  case tunnelCalls = "harmony-tunnel-calls"
  case tunnelCall = "harmony-tunnel-call"
  /// One of the caller's librarian asks, with its answer once there is one.
  case librarianAsk = "harmony-librarian-ask-state"
  case tunnelJobs = "harmony-tunnel-jobs"
  case subagents = "harmony-subagents"
  case folderInstructions = "harmony-folder-instructions"
  case tunnelJob = "harmony-tunnel-job"
  /// The messages with every word searched for, newest first.
  case search = "harmony-search"
  /// The caller's plan, entitlements and windows.
  case account = "harmony-account"
  /// The account's Apps and the catalog's, for the Plugins pages.
  case apps = "harmony-apps"
  /// One page of an App's functions, of one group or searched
  /// (docs/DATA.md, App functions).
  case appFunctions = "harmony-app-functions"
  /// The caller's context export state.
  case recording = "harmony-recording"
  /// One App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  case pluginHooks = "harmony-plugin-hooks"
  /// One App's timers (SCHEDULER.md).
  case timers = "harmony-timers"
  /// The caller's code review settings (REVIEW.md, Settings).
  case reviewSettings = "harmony-review-settings"
  /// The version control systems the caller can review (REVIEW.md, Adapters).
  case versionControlSystems = "harmony-version-control-systems"
  /// The caller's newest code reviews, without snapshots.
  case codeReviews = "harmony-code-reviews"
  /// One code review, whole.
  case codeReview = "harmony-code-review"
  /// The hooks other services called for the caller, newest first (docs/HOOKS.md).
  case hooks = "harmony-hooks"
  case linkedApps = "harmony-linked-apps"
  case linkedAppReviews = "harmony-linked-app-reviews"
  case linkedAppUsage = "harmony-linked-app-usage"
  /// The caller's feedback reports, newest first (docs/CLI.md, Data).
  case feedbackReports = "harmony-feedback-reports"
  /// Raw rows of one of the caller's tables, secrets left out (docs/CLI.md, Data).
  case rows = "harmony-rows"
  /// The caller's model requests over a time, oldest first (docs/USAGE.md).
  case modelUsage = "harmony-model-usage"
  /// A single definition for this owner.
  case bot = "harmony-bot"
  /// One page of this owner’s task timeline.
  case botTasks = "harmony-bot-tasks"
  /// One Bot definition with its activity and next run.
  case botStatus = "harmony-bot-status"
  /// A bounded page on a private Bot thread's active branch.
  case botHistory = "harmony-bot-history"
}

/// The names of Harmony's mutations.
public enum HarmonyMutationName: String, CaseIterable, Sendable {
  case projectSave = "harmony-project-save"
  case projectDelete = "harmony-project-delete"
  case conversationSave = "harmony-conversation-save"
  case conversationDelete = "harmony-conversation-delete"
  case conversationRead = "harmony-conversation-read"
  case conversationDismissFailure = "harmony-conversation-dismiss-failure"
  /// Records a title command: the worker names the conversation again.
  case conversationRetitle = "harmony-conversation-retitle"
  /// Creates a chat of long messages to try the app with (docs/DATA.md, Test chats).
  case testChatCreate = "harmony-test-chat-create"
  case send = "harmony-send"
  case stop = "harmony-stop"
  /// Puts an emoji on a message's bubble, or takes it off.
  case messageTapback = "harmony-message-tapback"
  case steer = "harmony-steer"
  case preferencesSave = "harmony-preferences-save"
  case artifactSave = "harmony-artifact-save"
  case artifactDelete = "harmony-artifact-delete"
  /// Conditional browser edits and atomic archive transfers.
  case browserChange = "harmony-browser-change"
  case appDataSave = "harmony-app-data-save"
  case appDataDelete = "harmony-app-data-delete"
  case pageSave = "harmony-page-save"
  case pageDelete = "harmony-page-delete"
  /// Creates or replaces one of an App's hooks (PLUGIN_ARCHITECTURE.md, Hooks).
  case pluginHookSave = "harmony-plugin-hook-save"
  case pluginHookDelete = "harmony-plugin-hook-delete"
  /// A delayed plugin run: a `once` timer (SCHEDULER.md).
  case pluginRunSchedule = "harmony-plugin-run-schedule"
  case pluginRunCancel = "harmony-plugin-run-cancel"
  case workFolderSave = "harmony-work-folder-save"
  /// Select a different saved folder on the same machine after a mount failed.
  case workFolderRepair = "harmony-work-folder-repair"
  case workFolderDelete = "harmony-work-folder-delete"
  case memoryDocumentSave = "harmony-memory-document-save"
  /// A person's edit of the conversation instructions the librarian keeps.
  case conversationInstructionsSave = "harmony-conversation-instructions-save"
  case memoryDelete = "harmony-memory-delete"
  case memoryPageSave = "harmony-memory-page-save"
  case memoryPageDelete = "harmony-memory-page-delete"
  /// A debug build's log lines, for the server's log.
  case deviceLog = "harmony-device-log"
  /// A report from an app's shake sheet.
  case feedbackSend = "harmony-feedback-send"
  /// Marks one of the caller's feedback reports resolved, with a note.
  case feedbackResolve = "harmony-feedback-resolve"
  /// Renames a publisher, for every App it publishes.
  case publisherRename = "harmony-publisher-rename"
  /// Adds or removes accounts of a publisher's members.
  case publisherMembers = "harmony-publisher-members"
  case modelLoginStart = "harmony-model-login-start"
  case modelLoginKey = "harmony-model-login-key"
  case modelEndpointAdd = "harmony-model-endpoint-add"
  case modelEndpointContext = "harmony-model-endpoint-context"
  case modelEndpointLight = "harmony-model-endpoint-light"
  case modelEndpointRemove = "harmony-model-endpoint-remove"
  case modelLoginFinish = "harmony-model-login-finish"
  case modelLoginDelete = "harmony-model-login-delete"
  case modelLoginOrder = "harmony-model-login-order"
  case tunnelDeviceSave = "harmony-tunnel-device-save"
  /// Starts, pauses or deletes the caller's Cloud computer.
  case cloudSet = "harmony-cloud-set"
  case tunnelDeviceRename = "harmony-tunnel-device-rename"
  case tunnelDeviceDelete = "harmony-tunnel-device-delete"
  case tunnelSeen = "harmony-tunnel-seen"
  case tunnelCallClaim = "harmony-tunnel-call-claim"
  case tunnelCallFinish = "harmony-tunnel-call-finish"
  case tunnelCallProgress = "harmony-tunnel-call-progress"
  case tunnelJobStop = "harmony-tunnel-job-stop"
  case tunnelRelay = "harmony-tunnel-relay"
  /// List a folder on one of the caller's computers.
  case tunnelFolders = "harmony-tunnel-folders"
  /// Makes the call of a button in a list a script showed.
  case tunnelShownPress = "harmony-tunnel-shown-press"
  /// Queues a Swift script on one of the caller's computers, outside any
  /// conversation (docs/CLI.md, `harmony work run`).
  case tunnelScriptRun = "harmony-tunnel-script-run"
  /// Queues a request for the librarian (docs/DATA.md, Asking the librarian).
  case librarianAsk = "harmony-librarian-ask"
  /// Owner only: forces an entitlement on or off, or back to the plan.
  case accountEntitlement = "harmony-account-entitlement"
  /// Owner only: whether the owner's limits apply.
  case accountEnforce = "harmony-account-enforce"
  /// Owner only: the plan the owner is on.
  case accountPlan = "harmony-account-plan"
  /// Adds a catalog App to the account, enabled.
  case appAdd = "harmony-app-add"
  /// Enables or disables one of the account's Apps.
  case appEnable = "harmony-app-enable"
  /// Makes a kept version of an App current.
  case appCurrent = "harmony-app-current"
  /// Removes an App from the account.
  case appRemove = "harmony-app-remove"
  /// Starts a context export session; needs the `context_export` entitlement.
  case recordingStart = "harmony-recording-start"
  /// Ends the account's context export session.
  case recordingStop = "harmony-recording-stop"
  /// Replaces the caller's code review settings (REVIEW.md, Settings).
  case reviewSettingsSave = "harmony-review-settings-save"
  /// Records a code review of a change (REVIEW.md, Requesting a review).
  case reviewRequest = "harmony-review-request"
  /// Hook sessions only: a review another Alight service asked for (docs/HOOKS.md).
  case hookReview = "harmony-hook-review"
  case linkedAppSave = "harmony-linked-app-save"
  /// Creates or changes one of the caller's bots (docs/BOTS.md, Definitions).
  case botSave = "harmony-bot-save"
  /// Edit the supplied fields on the latest saved Bot.
  case botEdit = "harmony-bot-edit"
  /// Save an assignment and start it atomically.
  case botStart = "harmony-bot-start"
  /// Change an Agent Bot's timer.
  case botSchedule = "harmony-bot-schedule"
  /// Choose the computer the Chat Bot runs on, or none.
  case botComputer = "harmony-bot-computer"
}
