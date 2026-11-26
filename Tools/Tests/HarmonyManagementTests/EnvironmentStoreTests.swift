import Foundation
import HarmonyManagement
import Testing

@Suite("Environment file")
struct EnvironmentStoreTests {
  @Test func missingFileIsEmpty() async throws {
    try await withTemporaryDirectory { directory in
      let store = EnvironmentStore(url: directory.appending(path: "server.env"))
      let actual = try store.load().values.isEmpty
      #expect(actual)
    }
  }

  @Test func roundTrips() async throws {
    try await withTemporaryDirectory { directory in
      let store = EnvironmentStore(url: directory.appending(path: "sub/server.env"))
      let settings = EnvironmentSettings(values: ["A": "1", "URL": "https://x/?a=b", "EMPTY": ""])
      try store.save(settings)
      let actual = try store.load()
      #expect(actual == settings)
    }
  }

  @Test func readsTheFormatTheCppToolWrote() async throws {
    try await withTemporaryDirectory { directory in
      let url = directory.appending(path: "server.env")
      try "CLERK_PUBLISHABLE_KEY=pk_test_x\nHARMONY_OWNER=user_1\n".write(to: url, atomically: true, encoding: .utf8)
      let actual = try EnvironmentStore(url: url).load().values
      #expect(actual == ["CLERK_PUBLISHABLE_KEY": "pk_test_x", "HARMONY_OWNER": "user_1"])
    }
  }

  @Test func setAndUnset() async throws {
    try await withTemporaryDirectory { directory in
      let store = EnvironmentStore(url: directory.appending(path: "server.env"))
      try store.set("A", to: "1")
      try store.set("B", to: "2")
      try store.set("A", to: "3")
      let actual1 = try store.load().values
      #expect(actual1 == ["A": "3", "B": "2"])
      try store.unset("A")
      let actual2 = try store.load().values
      #expect(actual2 == ["B": "2"])
      #expect(throws: ToolError.variableNotSet("A")) { try store.unset("A") }
      #expect(throws: ToolError.invalidVariableName("A=B")) { try store.set("A=B", to: "x") }
    }
  }

  @Test func fileIsPrivate() async throws {
    try await withTemporaryDirectory { directory in
      let store = EnvironmentStore(url: directory.appending(path: "server.env"))
      try store.set("A", to: "1")
      let permissions = try FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int
      #expect(permissions == 0o600)
    }
  }
}
