import Foundation
import HarmonyCore
import KwiftDB
import Testing

@testable import HarmonyClient

@Suite("Folder listing")
struct FolderListingTests {
  @Test("the text a server without a function answers is what the app looks for")
  func serverText() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "harmony-old-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let database = try Database(directory: directory)
    try await HarmonySchema.install(into: await database.tables())
    // The sync path answers a client with this failure's description.
    let server = SyncServer(database: database, functions: try HarmonyFunctions.make()) { $0 }
    var said = ""
    do { _ = try await server.mutate("harmony-tunnel-folders-unknown", as: .text("ada")) } catch {
      said = error.localizedDescription
    }
    #expect(said == "NoSuchFunction: harmony-tunnel-folders-unknown")
    #expect(FolderListingError.isMissingFunction(HarmonyError(refusal: said)))
    try FileManager.default.removeItem(at: directory)
  }

  @Test("only a server without the function is asked to forward the request instead")
  func oldServer() {
    #expect(FolderListingError.isMissingFunction(HarmonyError(refusal: "NoSuchFunction: harmony-tunnel-folders")))
    #expect(!FolderListingError.isMissingFunction(HarmonyError(refusal: "Mac is offline.")))
    #expect(!FolderListingError.isMissingFunction(FolderListingError.noAnswer))
  }
}
