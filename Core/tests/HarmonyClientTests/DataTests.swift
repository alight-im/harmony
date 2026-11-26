import HarmonyClient
import HarmonyCore
import KwiftDB
import Testing

@Suite("Live queries and mutations")
struct DataTests {
  @Test("a sent message shows in the messages query and a second send is refused", .timeLimit(.minutes(1)))
  func sendAndRefuse() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.running {
      try await harness.createProject()
      let connection = harness.connection
      let sent = try await connection.send(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Hello"),
          message: "m1", parent: nil, text: "hi", at: ClientHarness.at))
      #expect(sent == SentMessage(answered: "m1"))
      let messages = try await firstValue(of: connection.messages(in: "c1").values) { !$0.isEmpty }
      #expect(messages.map(\.text) == ["hi"])

      await #expect(throws: HarmonyError.replyAlreadyRunning) {
        try await connection.send(
          SendMessage(command: "k2", conversation: "c1", message: "m2", parent: "m1", text: "again", at: ClientHarness.at + 1))
      }
      await #expect(throws: HarmonyError.notFound(.conversation)) {
        try await connection.send(
          SendMessage(command: "k3", conversation: "nope", message: "m3", parent: nil, text: "x", at: ClientHarness.at + 2))
      }
    }
  }

  @Test("saved rows come back typed and stop answers whether anything ran", .timeLimit(.minutes(1)))
  func typedAnswers() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.running {
      let connection = harness.connection
      try await connection.saveProject(ProjectSave(project: "p1", title: "Harmony", at: ClientHarness.at))
      let projects = try await firstValue(of: connection.projects().values) { !$0.isEmpty }
      #expect(projects.first?.title == "Harmony")
      #expect(projects.first?.owner == "ada")
      try await connection.saveConversation(
        ConversationSave(conversation: "c1", project: "p1", title: "Notes", pinned: true, at: ClientHarness.at))
      let conversations = try await firstValue(of: connection.conversations().values) { !$0.isEmpty }
      #expect(conversations.first?.pinned == ClientHarness.at)
      #expect(try await connection.stop(StopReply(command: "s1", conversation: "c1", at: ClientHarness.at)) == .nothingRunning)
      #expect(try await connection.markConversationRead(ConversationTarget(conversation: "c1", at: ClientHarness.at)) == false)
      try await connection.deleteConversation(ConversationTarget(conversation: "c1", at: ClientHarness.at))
      let remaining = try await firstValue(of: connection.conversations().values) { $0.isEmpty }
      #expect(remaining.isEmpty)
    }
  }

  @Test("a streaming reply reaches the messages query chunk by chunk", .timeLimit(.minutes(1)))
  func streaming() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.running {
      try await harness.createProject()
      try await harness.connection.send(
        SendMessage(
          command: "k1", conversation: "c1", newConversation: NewConversation(project: "p1", title: "Hello"),
          message: "m1", parent: nil, text: "hi", at: ClientHarness.at))
      let messages = harness.connection.messages(in: "c1").values
      try await harness.server.change { run in
        let rows = HarmonyRows(run)
        let text = try await rows.streams().begin(id: "harmony:ada:a1:text")
        try await rows.save(
          MessageRecord(owner: "ada", conversation: "c1", message: "a1", parent: "m1", role: .assistant, text: "",
                        state: .streaming, textStream: text, created: ClientHarness.at + 1, updated: ClientHarness.at + 1))
      }
      for (sequence, chunk) in ["Hel", "lo!"].enumerated() {
        try await harness.server.change { run in
          try await HarmonyRows(run).streams().append("harmony:ada:a1:text", sequence: Number(Int64(sequence)), content: chunk)
        }
      }
      let done = try await firstValue(of: messages) { $0.last?.text == "Hello!" }
      #expect(done.last?.state == .streaming)
    }
  }

  @Test("ending a live query unsubscribes", .timeLimit(.minutes(1)))
  func unsubscribes() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await harness.running {
      _ = try await firstValue(of: harness.connection.projects()) { _ in true }
      let transport = harness.transport
      let deadline = ContinuousClock.now + .seconds(10)
      while await transport.unsubscribes == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
      #expect(await transport.unsubscribes == 1)
    }
  }

  @Test("mutations made offline are applied locally and answered after connecting", .timeLimit(.minutes(1)))
  func offlineMutation() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    try await withThrowingTaskGroup(of: Void.self) { group in
      // Asked for before any session runs.
      group.addTask {
        try await harness.connection.saveProject(
          ProjectSave(project: "p1", title: "Offline", at: ClientHarness.at))
      }
      try await harness.running {
        try await group.waitForAll()
        let projects = try await firstValue(of: harness.connection.projects().values) { !$0.isEmpty }
        #expect(projects.map(\.title) == ["Offline"])
      }
    }
  }

  @Test("a live query shows the local value at once, marks it synced later, and follows local mutations offline", .timeLimit(.minutes(1)))
  func snapshots() async throws {
    let harness = try await ClientHarness()
    defer { harness.cleanUp() }
    // One session first, so the replica knows its identity and holds the row.
    // A reader stays subscribed past the session: dropping every subscription
    // makes the server release the rows, so nothing would be cached.
    try await withThrowingTaskGroup(of: Void.self) { readers in
      readers.addTask { for try await _ in harness.connection.projects() {} }
      try await harness.running {
        try await harness.createProject()
        let synced = try await firstValue(of: harness.connection.projects()) { $0.isSynced && !$0.value.isEmpty }
        #expect(synced.value.map(\.title) == ["Personal"])
      }
      readers.cancelAll()
    }
    // Offline now: the cached row shows at once, not synced.
    let query = harness.connection.projects()
    let cached = try await firstValue(of: query) { _ in true }
    #expect(cached.value.map(\.title) == ["Personal"])
    #expect(!cached.isSynced)

    // A local mutation changes the offline value; its answer waits for a session.
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        try await harness.connection.saveProject(
          ProjectSave(project: "p2", title: "Work", at: ClientHarness.at + 1))
      }
      let local = try await firstValue(of: query) { $0.value.count == 2 }
      #expect(!local.isSynced)
      // Reconnecting syncs it and answers the mutation.
      try await harness.running {
        try await group.waitForAll()
        let again = try await firstValue(of: query) { $0.isSynced && $0.value.count == 2 }
        #expect(again.value.count == 2)
      }
    }
  }
}
