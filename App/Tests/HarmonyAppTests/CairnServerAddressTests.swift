import Testing

@testable import HarmonyApp

@Suite("Cairn server addresses")
struct CairnServerAddressTests {
  @Test("accepts web addresses and rejects credentials or non-web schemes")
  func validation() {
    #expect(CairnServerAddress.url(from: " https://cairn.example/base ")?.absoluteString == "https://cairn.example/base")
    #expect(CairnServerAddress.url(from: "http://localhost:8800")?.host == "localhost")
    #expect(CairnServerAddress.url(from: "ftp://cairn.example") == nil)
    #expect(CairnServerAddress.url(from: "https://user:secret@cairn.example") == nil)
    #expect(CairnServerAddress.url(from: "not a server") == nil)
  }
}
