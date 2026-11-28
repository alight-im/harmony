import Foundation
import HarmonyHSR
import HSRVersionControlAdapters
import Synchronization

/// Answers commands from a table of recorded answers, keyed by the command
/// line's first words, and remembers every command it ran.
final class RecordedCommandRunner: VersionControlCommandRunner {
  struct Ran: Equatable {
    var arguments: [String]
    var directory: String?
    var input: String?
  }

  private let answers: [(prefix: [String], result: HSRCommandResult)]
  private let ran = Mutex<[Ran]>([])

  init(_ answers: [(prefix: [String], output: String)]) {
    self.answers = answers.map { ($0.prefix, HSRCommandResult(exitCode: 0, output: $0.output)) }
  }

  /// Every command run, executable first.
  var commands: [Ran] { ran.withLock { $0 } }

  func run(_ executable: String, _ arguments: [String], in directory: String?, input: Data?) throws -> HSRCommandResult {
    let line = [executable] + arguments
    ran.withLock { $0.append(Ran(arguments: line, directory: directory, input: input.map { String(decoding: $0, as: UTF8.self) })) }
    guard let answer = answers.first(where: { line.starts(with: $0.prefix) }) else {
      return HSRCommandResult(exitCode: 1, output: "no recorded answer for \(line.joined(separator: " "))")
    }
    return answer.result
  }
}

/// A ledger in memory.
final class MemoryPublishLedger: ReviewPublishLedger {
  private let steps = Mutex<[String: Int]>([:])

  func completedSteps(of review: String) throws -> Int { steps.withLock { $0[review] ?? 0 } }
  func record(_ count: Int, of review: String) throws { steps.withLock { $0[review] = count } }
}
