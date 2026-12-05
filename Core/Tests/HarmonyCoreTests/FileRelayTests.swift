import Foundation
import HarmonyCore
import KwiftDB
import Testing

@Suite struct FileRelayTests {
  @Test(arguments: ["formats", "convert"])
  func generalConversionsUseTheSmallFileEnvelope(_ operation: String) throws {
    let payload = Data([1, 2, 3])
    let bytes = try FileWorkCall.encode(operation: operation, payload: payload)
    let call = try FileWorkCall.decode(bytes)
    #expect(call.operation == operation && call.payload == payload)
    #expect(throws: FunctionFailure.self) { try FileWorkCall.encode(operation: operation, payload: Data(count: 4097)) }
  }

  @Test func orderedPDFsHaveSeparateBoundsAndCannotSelectVideoOperations() throws {
    let payload = Data(count: 16 * 1024)
    let pdf = try FileWorkCall.encode(operation: "pdf", payload: payload)
    #expect(try FileWorkCall.decode(pdf).payload == payload)
    #expect(!VideoWorkCall.matches(pdf))
    #expect(throws: FunctionFailure.self) { try FileWorkCall.encode(operation: "decode", payload: payload) }
    #expect(throws: FunctionFailure.self) { try FileWorkCall.encode(operation: "proxy", payload: Data([1])) }
    #expect(throws: FunctionFailure.self) { try FileWorkCall.encode(operation: "pdf", payload: Data(count: 18_433)) }
  }

  @Test func filePickerRequiresTheCurrentFolder() {
    var chat = ConversationRecord(owner: "me", conversation: "work", title: "", kind: .work,
      folder: "/work", device: "computer", created: 1, updated: 1)
    func allowed(_ record: ConversationRecord) -> Bool {
      FileWorkCall.permits(record, owner: "me", conversation: "work", device: "computer", folder: "/work")
    }
    #expect(allowed(chat))
    chat.parent = "other"
    #expect(!allowed(chat))
    chat.parent = nil
    chat.folder = "/somewhere"
    #expect(!allowed(chat))
  }
}
