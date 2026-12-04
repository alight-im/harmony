#if os(macOS) || os(Linux)
import Foundation
import Synchronization
import Testing

@testable import HarmonyHSR

@Suite("Showing a script's values")
struct ShowTests {
  private struct State: RawRepresentable { var rawValue: String }
  private struct Machine {
    var id: String
    var state: State?
    var cores: Int
    var tags: [String] = []
  }
  private static let machines = [
    Machine(id: "web", state: State(rawValue: "running"), cores: 2), Machine(id: "old", state: nil, cores: 4),
  ]

  @Test("modifiers make typed cells, badges, sections and details")
  func modifiers() {
    let list = Show(Self.machines).title("Machines").column("Machine", \.id).badge("State", \.state)
      .grouped(by: \.cores).detail("Tags", \.tags.count).list
    #expect(list.title == "Machines")
    #expect(list.columns.map(\.style) == [.plain, .badge])
    #expect(list.rows.map(\.cells) == [[.text("web"), .text("running")], [.text("old"), .none]])
    #expect(list.rows.map(\.group) == ["2", "4"])
    #expect(list.rows[0].details == [HSRShownList.Field(name: "Tags", value: .integer(0))])
    #expect(list.text(shown: true) == "Shown to the person: \"Machines\", 2 rows\nMachine | State\nweb | running\nold | -")
  }

  @Test("without columns the row type's own single values are shown")
  func ownColumns() {
    #expect(Show(Self.machines).list.columns.map(\.name) == ["id", "state", "cores"])
    #expect(Show(["a", "b"]).list.rows.map(\.cells) == [[.text("a")], [.text("b")]])
  }

  @Test("a long list is cut, and says how long it was")
  func longList() {
    let list = Show(Array(0..<1_000)).list
    #expect(list.rows.count == HSRShownList.mostRows)
    #expect(list.total == 1_000)
    #expect(list.text(shown: true).hasSuffix("… 800 more rows"))
  }

  @Test("a script's lists reach the host whole, in order, the last when the script ends")
  func script() async throws {
    let heard = Mutex<[HSRShownList]>([])
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 60, shows: { list in heard.withLock { $0.append(list) } })
    let script = """
      struct Machine { var name: String; var state: String?; var cost: Double }
      let machines = [Machine(name: "web", state: "running", cost: 0.5), Machine(name: "old", state: nil, cost: 2)]
      Show(machines).title("Machines").column("Name", \\.name).badge("State", \\.state)
      Show(machines)
        .column("Cost", \\.cost)
      """
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let output = try await HSRWasmModule(bytes: bytes).runWASI(in: .temporaryDirectory, capabilities: router)
    let lists = heard.withLock { $0 }
    #expect(lists.map(\.title) == ["Machines", nil])
    #expect(lists.first?.rows.first?.cells == [.text("web"), .text("running")])
    #expect(lists.last?.rows.map(\.cells) == [[.number(0.5)], [.number(2)]])
    #expect(output.hasPrefix("Shown to the person: \"Machines\", 2 rows\nName | State\nweb | running\nold | -\n"))
  }

  @Test("a button holds its call, says what it really is, and makes nothing until pressed")
  func button() throws {
    let show = Show(Self.machines)
      .action("Stop", destructive: true) {
        try HSRAWS.call(service: "ec2", operation: "stop-instances", input: $0.id, on: "mac")
      }
      .action("Nothing") { $0.id }
      .action("Two") { machine in
        let first = Result { try HSRAWS.call(service: "ec2", operation: "describe-instances", input: machine.id) }
        return (first, try HSRAWS.call(service: "ec2", operation: "reboot-instances", input: machine.id))
      }
    let list = show.list
    #expect(list.rows.map { $0.actions.map(\.name) } == [["Stop"], ["Stop"]])
    let call = try #require(list.rows.first?.actions.first).call
    #expect(call.machine == "mac")
    let target = try call.target()
    #expect([target.app, target.operation] == ["aws", "ec2 stop-instances"])
    let row = try Show(["i-1"]).action("Stop") {
      var options = HSRAWS.Call()
      options.region = "us-east-1"
      options.confirmed = true
      return try HSRAWS.call(
        service: "ec2", operation: "stop-instances", input: "{\"InstanceIds\":[\"\($0)\"],\"Force\":true}", options)
    }.list.rows.first
    #expect(try row?.actions.first?.call.inputs() == "Force: yes\nInstanceIds: i-1\nAWS region: us-east-1")
    #expect(try HSRWire.decode(HSRHostRequest.self, from: call.request).on == nil)
    #expect(show.problems.count == 2)
    #expect(list.text(shown: true).hasSuffix("Buttons the person can press: Stop"))
  }

  @Test("a button that changes a file changes nothing until it is pressed")
  func fileButton() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    let files = HSRFileSystem(root: folder)
    try files.write("before", to: "note.txt")
    let list = Show(["note.txt"])
      .action("Write") { try files.write("after", to: $0) }
      .action("Delete", destructive: true) { try files.delete($0) }
      .action("Replace") { try StringReplace.apply(HSRTextReplacement(path: $0, find: "before", replace: "after"), in: files) }
      .list
    #expect(list.rows.first?.actions.map(\.name) == ["Write", "Delete", "Replace"])
    #expect(try files.read("note.txt") == "before")
    let write = try #require(list.rows.first?.actions.first).call
    #expect(try write.target().operation == "files.write")
    #expect(try write.inputs() == "path: note.txt\ntext: after")
    let long = try #require(Show(["a"]).action("Write") { try files.write(String(repeating: "x", count: 900), to: $0) }.list.rows.first?.actions.first)
    #expect(try long.call.inputs()?.hasSuffix("… (cut)") == true)
    #expect(throws: HSRFileError.missing("gone.txt")) { try files.read("gone.txt") }
  }

  /// The one button of a list whose button makes `call`, if it was kept.
  private func kept(_ call: @escaping (String) throws -> Any) -> HSRRecordedCall? {
    Show(["a"]).action("Do", call).list.rows.first?.actions.first?.call
  }

  private func aws(_ input: String) -> HSRRecordedCall? {
    kept { _ in try HSRAWS.call(service: "ec2", operation: "stop-instances", input: input) }
  }

  @Test("each value is cut by itself, so no long one hides another")
  func longValues() throws {
    let long = String(repeating: "x", count: 500)
    let text = try #require(try aws("{\"A\":\"\(long)\",\"Force\":true}")?.inputs())
    #expect(text.hasSuffix("… (cut)\nForce: yes"))
    #expect(!text.contains(long))
  }

  @Test("past the last line every name and option still shows, and the rest are counted")
  func manyLines() throws {
    let ids = (0..<60).map { "\"i-\($0)\"" }.joined(separator: ",")
    let lines = try #require(try aws("{\"Ids\":[\(ids)],\"Skip\":true}")?.inputs()).split(separator: "\n")
    #expect(lines.count == 21)
    #expect(lines.contains("Skip: yes"))
    #expect(lines.last == "and 41 more")
  }

  @Test("no name or value can pass for another line or one of AWS's options")
  func faked() throws {
    let text = try #require(
      try aws("{\"AWS region\":\"a\",\"Name\":\"x\\nForce: no\\u202E\",\"b: c\":\"d  e\"}")?.inputs())
    #expect(
      text == "AWS\\u{20}region: a\nName: x\\nForce: no\\u{202E}\nb\\u{3A}\\u{20}c: d \\u{20}e")
    let target = try #require(
      try kept { _ in try HSRAWS.call(service: "ec2\nOn desk", operation: "stop") }?.target())
    #expect(!target.operation.contains("\n"))
  }

  @Test("empty and null inside an input are said")
  func emptyValues() throws {
    #expect(try aws("{\"A\":[],\"B\":{},\"C\":null,\"D\":{\"E\":null}}")?.inputs()
      == "A: empty\nB: empty\nC: none\nD.E: none")
    #expect(try aws("{}")?.inputs() == nil)
  }

  @Test("an input whose reading is not certain makes no button")
  func unreadable() {
    #expect(aws("{\"Force\":false,\"F\\u006frce\":true}") == nil)
    #expect(aws("{\"A\":[{\"B\":1},{\"B\":2}]}") != nil)
    #expect(aws("{\"A\":NaN,\"P\":\"\(String(repeating: "x", count: 200))\"}") == nil)
  }

  @Test("the App a call is made for and its helper are named")
  func appAndHelper() throws {
    let call = try #require(kept { _ in
      try HSRRemoteCall.call(plugin: "demo", component: .helper, operation: "go", request: ["x"], appID: "notes", as: Bool.self)
    })
    #expect(try call.inputs() == "For the App: notes\nApp component: helper\nvalue: x")
  }

  @Test("a button cannot message a Bot, and a request over its limit is left out")
  func refusedCalls() {
    let show = Show(["a"])
      .action("Message") { try HSR.bots.stop($0) }
      .action("Huge") { try HSRAWS.call(service: "s3api", operation: "put", input: "{\"A\":\"\(String(repeating: $0, count: 5_000))\"}") }
    #expect(show.list.rows.first?.actions.isEmpty == true)
    #expect(show.problems.contains { $0.contains("a button cannot message a Bot") })
    #expect(show.problems.count == 2)
  }

  @Test("a Show inside a list's closures ends, and a button's shows nothing")
  func nested() async throws {
    let heard = Mutex<[HSRShownList]>([])
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 60, shows: { list in heard.withLock { $0.append(list) } })
    let script = """
      Show(["outer"]).title("Outer")
        .column("Name", { row in _ = Show(["column"]).title("Inner"); return row })
        .action("Look") { Show([$0]) }
      """
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let output = try await HSRWasmModule(bytes: bytes).runWASI(in: .temporaryDirectory, capabilities: router)
    let lists = heard.withLock { $0 }
    #expect(lists.first?.title == "Outer")
    #expect(lists.first?.rows.first?.actions.isEmpty == true)
    #expect(output.contains("its closure calls no HSR function"))
  }

  @Test("each look has its form for the person")
  func looks() {
    let fields = Show(Self.machines[0]).title("Web").inChat().list
    #expect(fields.look == .fields)
    #expect(fields.columns.map(\.name) == ["id", "state", "cores", "tags"])
    #expect(fields.rows.map { $0.cells.prefix(3) } == [[.text("web"), .text("running"), .integer(2)]])
    #expect(fields.inChat == true)
    #expect(fields.text(shown: true) == "Web\nid: web\nstate: running\ncores: 2\ntags: []")

    let log = Show(HSRCommandResult(exitCode: 1, output: (0..<300).map { "line \($0)" }.joined(separator: "\n") + "\n")).list
    #expect(log.look == .log(exitCode: 1))
    #expect(log.total == 300 && log.rows.count == HSRShownList.mostRows)
    #expect(log.rows.last?.cells == [.text("line 299")])
    #expect(log.inChat == false)

    let text = Show("one\r\ntwo").list
    #expect(text.look == .text)
    #expect(text.rows.map(\.cells) == [[.text("one")], [.text("two")]])
    #expect(Show(42).list.rows.map(\.cells) == [[.text("42")]])
    #expect(Show(["b": 2, "a": 1]).list.rows.map(\.cells) == [[.text("a"), .integer(1)], [.text("b"), .integer(2)]])
    #expect(Show([1, 2, 3].dropFirst()).list.rows.map(\.cells) == [[.integer(2)], [.integer(3)]])
    #expect(Show(Set(["x"])).list.rows.map(\.cells) == [[.text("x")]])
  }

  @Test("a search result needs nothing but Show")
  func search() {
    var unsearched = HSRUnsearched()
    unsearched.addNotOnDisk()
    let result = HSRSearchResult(
      matches: [HSRMatch(path: "a.swift", line: 3, text: "let x")], total: 9, truncated: true, unsearched: unsearched)
    let list = Show(result).list
    #expect(list.look == nil)
    #expect(list.columns.map(\.name) == ["File", "Line", "Text"])
    #expect(list.rows.map(\.cells) == [[.text("a.swift"), .integer(3), .text("let x")]])
    #expect(list.total == 9)
    #expect(list.title?.contains("not everything searched") == true)
    #expect(Show(result.matches).list.columns.map(\.name) == ["File", "Line", "Text"])
  }

  @Test("a command's result inside a row or a sentence reads as its words")
  func resultAsWords() {
    struct Line {
      var path: String
      var answer: HSRCommandResult
    }
    let failed = HSRCommandResult(exitCode: 1, output: "no index\n")
    let list = Show([Line(path: "docs", answer: failed)]).column("Path") { $0.path }.column("Answer") { $0.answer }.list
    #expect(list.rows.first?.cells == [.text("docs"), .text("no index\nexit code 1")])
    #expect("\(HSRCommandResult(exitCode: 0, output: "ready\n"))" == "ready")
    #expect("\(HSRCommandResult(exitCode: 3, output: ""))" == "exit code 3")
  }

  /// What `script` shows the person, and what the model reads.
  private func run(_ script: String, in folder: URL) async throws -> (lists: [HSRShownList], output: String) {
    let heard = Mutex<[HSRShownList]>([])
    let router = HSRCapabilityRouter(
      workFolder: folder, timeoutSeconds: 60, shows: { list in heard.withLock { $0.append(list) } })
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    let output = try await HSRWasmModule(bytes: bytes).runWASI(in: folder, capabilities: router)
    return (heard.withLock { $0 }, output)
  }

  @Test("the model reads a short text of each look, and .inChat() travels with it")
  func modelText() async throws {
    let folder = URL.temporaryDirectory.appending(path: "hsr-show-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
    try "first\nneedle here\n".write(to: folder.appending(path: "a.txt"), atomically: true, encoding: .utf8)
    let (lists, output) = try await run(
      """
      Show(try HSR.files.search("needle").run())
      Show(HSRCommandResult(exitCode: 2, output: "boom\\n"))
      struct Box { var width: Int; var name: String? }
      Show(Box(width: 3, name: nil)).inChat()
      Show("plain words")
      Show(7)
      let kept = Show(["held"])
      kept.title("Kept")
      """, in: folder)
    #expect(lists.map(\.look) == [nil, .log(exitCode: 2), .fields, .text, .text, nil])
    #expect(lists.map(\.inChat) == [false, false, true, false, false, false])
    #expect(lists.last?.title == "Kept")
    #expect(output.contains("1 of 1 matches\na.txt:2: needle here\n"), "\(output)")
    #expect(output.contains("boom\nexit code 2\nwidth: 3\nname: -\nplain words\n7\n"), "\(output)")
  }

  @Test("a line is sent when its statement ends, not at the next one or the end")
  func immediately() async throws {
    let heard = Mutex<[HSRShownList]>([])
    let sentBeforeTheCall = Mutex<[String?]>([])
    let printed = Mutex(Data())
    let readBeforeTheCall = Mutex("")
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 60,
      relay: { _, _ in
        sentBeforeTheCall.withLock { sent in sent = heard.withLock { $0.map(\.title) } }
        let deadline = ContinuousClock.now + .seconds(5)
        while printed.withLock({ !$0.contains(Data("milestone".utf8)) }), ContinuousClock.now < deadline { Thread.sleep(forTimeInterval: 0.02) }
        readBeforeTheCall.withLock { read in read = printed.withLock { String(decoding: $0, as: UTF8.self) } }
        return try HSRWire.encode(HSRHostResponse.success("answer"))
      },
      localMachine: "here", liveOutput: { chunk in printed.withLock { $0.append(chunk) } },
      shows: { list in heard.withLock { $0.append(list) } })
    let script = """
      Show("milestone").title("Built").inChat()
      _ = try HSRRemoteCall.call(plugin: "demo", operation: "slow", request: "", on: "elsewhere", as: String.self)
      """
    let bytes = try await HSRScriptCompiler.shared.compile(script, timeoutSeconds: 600)
    _ = try await HSRWasmModule(bytes: bytes).runWASI(in: .temporaryDirectory, capabilities: router)
    #expect(sentBeforeTheCall.withLock { $0 } == ["Built"])
    #expect(readBeforeTheCall.withLock { $0 } == "Built\nmilestone\n")
  }

  @Test("every use of a printing function is found, on its line", arguments: [
    ("print(1)", ["print:1"]),
    ("let a = 1; print(a); debugPrint(a)", ["print:1", "debugPrint:1"]),
    ("for x in [1] {\n  if x > 0 { dump(x) }\n}", ["dump:2"]),
    ("Show(\"\\(print(1))\")", ["print:1"]),
    ("let s = \"\"\"\n  a \\(\"b\\(dump(2))\")\n  \"\"\"", ["dump:2"]),
    ("Show(#\"a \\#(print(1))\"#)", ["print:1"]),
    ("Swift.print(1)\nSwift . dump(2)", ["Swift.print:1", "Swift.dump:2"]),
    ("[1].forEach(print)", ["print:1"]),
    ("func print(_ s: String) { Swift.print(s) }\nprint(\"a\")", ["Swift.print:1"]),
    ("let r = /\"/\nprint(r)", ["print:2"]),
    ("puts(\"a\")\nprintf(\"b\")\nfputs(\"c\", stdout)", ["puts:1", "printf:2", "stdout:3"]),
    ("FileHandle.standardOutput.write(data)", ["FileHandle.standardOutput:1"]),
  ])
  func printing(script: String, uses: [String]) {
    #expect(HSRScriptOutputCheck.uses(in: script).map { "\($0.name):\($0.line)" } == uses)
  }

  @Test("comments, strings, members and a script's own names are not printing", arguments: [
    "// print(1)\n/* dump(2) /* debugPrint(3) */ print(4) */",
    "Show(\"print(1)\")\nShow(#\"\\(print(1))\"#)\nShow(\"\"\"\n  print(2)\n  \"\"\")",
    "logger.print(1)\nx.dump()",
    "func dump(_ x: Int) { Show(x) }\ndump(1)",
    "let dump = 1\nShow(dump + 1)",
    "f(print: true)",
    "let stdout = result.stdout\nShow(stdout)\nShow(result.standardOutput)",
    "Show(a / b) // print(c / d)",
  ])
  func notPrinting(script: String) {
    #expect(HSRScriptOutputCheck.uses(in: script).isEmpty)
  }

  @Test("a script that prints is refused before it is compiled")
  func refused() async {
    await #expect(throws: HSRScriptCompilerError.printsOutput(["line 2: `print`"])) {
      _ = try await HSRScriptCompiler.shared.compile("Show(1)\nprint(2)")
    }
  }

  @Test("a script launches a skill, and an App's plugin or a host without skills cannot")
  func skills() throws {
    let launched = Mutex<[String]>([])
    let router = HSRCapabilityRouter(
      workFolder: .temporaryDirectory, timeoutSeconds: 5, launchesSkill: { name in launched.withLock { $0.append(name) } })
    let request = try HSRWire.encode(HSRHostRequest(
      plugin: "HSR", operation: "skills.launch", payload: try HSRWire.encode(["swift"])))
    #expect(try HSRWire.decode(HSRHostResponse.self, from: router.respond(to: request)).error == nil)
    let plugins = HSRPluginModuleSession(known: [:])
    let fromApp = router.respond(to: request, fromApp: "demo", plugins: plugins)
    #expect(try HSRWire.decode(HSRHostResponse.self, from: fromApp).error != nil)
    let elsewhere = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 5)
    #expect(try HSRWire.decode(HSRHostResponse.self, from: elsewhere.respond(to: request)).error != nil)
    #expect(launched.withLock { $0 } == ["swift"])
  }

  @Test("an App's plugin cannot show the person anything")
  func plugin() throws {
    let router = HSRCapabilityRouter(workFolder: .temporaryDirectory, timeoutSeconds: 5, shows: { _ in })
    let request = try HSRRemoteCall.request(
      plugin: "HSR", operation: "show", payload: HSRWire.encode(Show(["a"]).list), appID: nil)
    let answer = router.respond(to: request, fromApp: "demo", plugins: HSRPluginModuleSession(known: [:]))
    #expect(throws: (any Error).self) { try HSRRemoteCall.payload(of: answer) }
  }
}
#endif
