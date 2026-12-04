import Foundation
import Testing

@testable import HarmonyApp

/// People read what happened and what to do, never an error's own text.
struct ErrorExplanationTests {
  private enum Written: LocalizedError {
    case full
    var errorDescription: String? { "Your list is full. Remove something first." }
  }

  private enum Unworded: Error { case internalDetail(String) }

  @Test func aWrittenReasonIsShownAsItIs() {
    #expect(explanation(of: Written.full) == "Your list is full. Remove something first.")
  }

  @Test func systemFailuresSayWhatToDo() {
    #expect(explanation(of: URLError(.notConnectedToInternet)).contains("Connect to the internet"))
    #expect(explanation(of: URLError(.timedOut)).contains("Try again"))
    #expect(explanation(of: CocoaError(.fileWriteOutOfSpace)).contains("Free some space"))
    #expect(explanation(of: CocoaError(.fileReadNoSuchFile)).contains("Choose it again"))
    #expect(explanation(of: CancellationError()).contains("stopped"))
  }

  @Test func anUnknownErrorKeepsItsTextOffTheScreen() {
    let shown = explain(Unworded.internalDetail("row 4711"))
    #expect(!shown.contains("4711") && !shown.contains("Unworded"))
    #expect(shown.contains("Try again"))
  }
}
