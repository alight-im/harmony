import Foundation
import Testing

@testable import HarmonyClient

@Suite("Web sources")
struct WebSourceTests {
  @Test("a web tool's numbered sources become title, address and site")
  func parsesSources() {
    let output = """
      [1] LLM API Pricing Table
      https://www.reqkey.com/tools/llm-pricing (2026-11-10)
      Prices verified.

      [2] https://9to5mac.com/
      https://9to5mac.com/
      Could not read https://broken.example
      """
    let sources = WebSource.parse(output)
    #expect(sources.map(\.id) == [1, 2])
    #expect(sources.first?.title == "LLM API Pricing Table")
    #expect(sources.first?.site == "reqkey.com")
    #expect(sources.first?.iconURL?.absoluteString == "https://www.reqkey.com/favicon.ico")
    #expect(sources.last?.site == "9to5mac.com")
  }

  @Test("text without sources has none")
  func plainText() {
    #expect(WebSource.parse("just an answer\n[not a source]").isEmpty)
  }
}
