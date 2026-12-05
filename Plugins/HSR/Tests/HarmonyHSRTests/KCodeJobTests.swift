import Foundation
import HarmonyHSR
import Testing

extension KCodeOutpostTests {
  @Test func localJobsAreBoundToWorkAndReturnTheAcceptedID() throws {
    var build = HSRKCode.Build()
    build.package = "Tools/My Package"
    build.product = "Runner"
    build.configuration = .release
    let start = try command(.startBuild, build)
    #expect(start.directory == ".")
    #expect(start.arguments == [
      "build", "--configuration", "Release", "--product", "Runner",
      "--package", "Tools/My Package", "--work-folder", ".", "--detach",
    ])
    let id = UUID().uuidString.lowercased()
    let response = try start.response(to: HSRCommandResult(exitCode: 0, output: id + "\n"))
    #expect(try HSRWire.decode(String.self, from: response) == id)
    var test = HSRKCode.Test()
    test.target = "ParserTests"
    test.filter = "ParserTests/parse"
    let submitted = try command(.startTest, test)
    #expect(submitted.arguments == [
      "test", "--configuration", "Debug", "--target", "ParserTests", "--filter", "ParserTests/parse",
      "--package", ".", "--work-folder", ".", "--detach",
    ])
  }

  @Test func remoteJobsKeepTheirOutpostAndExplicitEditScope() throws {
    var build = HSRKCode.ABSBuild()
    build.package = "Tools/Editor"
    build.products = ["Editor", "Indexer"]
    build.edits = .package
    let submission = try command(.startABSBuild, build)
    #expect(submission.arguments == [
      "build", "--build-system", "abs", "--no-kios", "--configuration", "Debug", "--products",
      "Editor", "Indexer", "--include-edits", "--package", "Tools/Editor", "--work-folder", ".", "--detach",
    ])
    var test = HSRKCode.ABSTest()
    test.package = "Tools/Editor"
    test.outpost = "builder.mesh"
    test.filter = "EditorTests|IndexerTests"
    test.edits = .graph
    test.jobs = 3
    let submitted = try command(.startABSTest, test)
    #expect(submitted.directory == ".")
    #expect(submitted.arguments == [
      "test", "--build-system", "abs", "--no-kios", "--filter", test.filter, "--outpost", test.outpost,
      "--jobs", "3", "--include-graph-edits", "--package", test.package, "--work-folder", ".", "--detach",
    ])
  }

  @Test func rejectedRequestsNeverBecomeDetachedCommands() throws {
    var build = HSRKCode.ABSBuild()
    build.dryRun = true
    #expect(throws: (any Error).self) { try command(.startABSBuild, build) }
    var local = HSRKCode.Build()
    local.package = "../outside"
    #expect(throws: HSRToolError.self) { try command(.startBuild, local) }
    var test = HSRKCode.Test()
    test.filter = ".*"
    #expect(throws: (any Error).self) { try command(.startTest, test) }
    #expect(HSRKCodeJobCommand.Operation(rawValue: "workflow") == nil)
    #expect(HSRKCodeJobCommand.Operation(rawValue: "startRun") == nil)
    for operation in [HSRKCodeJobCommand.Operation.status, .logs, .cancel] {
      for input in ["", "--follow", "../logs", "00000000-0000-0000-0000-000000000000\n--follow"] {
        #expect(throws: (any Error).self) { try command(operation, input) }
      }
    }
  }

  @Test func statusMatchesOnlyTheRequestedJob() throws {
    let job = JobSummary()
    let status = try command(.status, job.id)
    #expect(status.arguments == ["status", job.id, "--kten", "--work-folder", "."])
    let result = try encoded([job])
    let response = try status.response(to: result)
    let summary = try HSRWire.decode(HSRKCode.Job.self, from: response)
    #expect(summary.id == job.id && summary.state == .running && summary.operation == .test)
    #expect(summary.remote && summary.progress == "3/5" && summary.exitCode == nil)
    for invalid in [try encoded([]), try encoded([JobSummary()]), try encoded([job, JobSummary()]),
                    HSRCommandResult(exitCode: 0, output: "invalid!"), HSRCommandResult(exitCode: 1, output: "refused")] {
      #expect(throws: (any Error).self) { try status.response(to: invalid) }
    }
  }

  @Test func logsAndCancellationKeepTheCommandResultAndWorkBinding() throws {
    let id = UUID().uuidString.lowercased()
    for operation in [HSRKCodeJobCommand.Operation.logs, .cancel] {
      let action = try command(operation, id)
      #expect(action.arguments == [operation.rawValue, id, "--work-folder", "."])
      let refusal = HSRCommandResult(exitCode: 1, output: "Unavailable for this Work folder")
      let response = try action.response(to: refusal)
      #expect(try HSRWire.decode(HSRCommandResult.self, from: response) == refusal)
    }
  }

  @Test func listsRecentJobsWithoutReadingTheirLogs() throws {
    let list = try command(.jobs, "")
    #expect(list.arguments == ["status", "--kten", "--work-folder", "."])
    let jobs = (0..<64).map { _ in JobSummary() }
    let result = try encoded(jobs)
    let clock = ContinuousClock()
    let start = clock.now
    for _ in 0..<100 {
      let response = try list.response(to: result)
      let summaries = try HSRWire.decode([HSRKCode.Job].self, from: response)
      #expect(summaries.map(\.id) == jobs.map(\.id))
    }
    print("Decoded 100 KCode job pages in \(start.duration(to: clock.now)).")
  }

  private func command(_ operation: HSRKCodeJobCommand.Operation, _ value: some Encodable) throws -> HSRKCodeJobCommand {
    try HSRKCodeJobCommand(operation: operation, payload: HSRWire.encode(value))
  }

  /// The CLI's external contract uses plain state and operation names.
  private struct JobSummary: Encodable {
    let id = UUID().uuidString.lowercased()
    let operation = "test"
    let remote = true
    let state = "running"
    let submitted = 1.0
    let started = 2.0
    let progress = "3/5"
    let bytes = 128
    let label = "EditorTests"
  }

  private func encoded(_ jobs: [JobSummary]) throws -> HSRCommandResult {
    HSRCommandResult(exitCode: 0, output: try HSRWire.encode(jobs).base64EncodedString() + "\n")
  }
}
