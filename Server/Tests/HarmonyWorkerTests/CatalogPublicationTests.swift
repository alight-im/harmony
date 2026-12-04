import HarmonyCore
import KwiftDB
import Testing
@testable import HarmonyWorker

struct CatalogPublicationTests {
  @Test func restartingDoesNotRewriteFunctions() async throws {
    let harness = try await SyncHarness()
    let server = await harness.server
    try await server.change { run in
      try await HarmonyRows(run).save(PublisherRecord(publisher: "studio", name: "Studio", members: ["author"], updated: 1))
    }
    let details = AppDetails(name: "Files", summary: "", description: "", publisher: "studio", icon: nil,
      hasUI: false, hasPlugin: true, hasHelper: false, functions: [], module: "Files")
    let functions = (0..<2_000).map {
      AppDetails.Function(name: "Files.read\($0)", header: "", description: "", access: "read", group: "Files")
    }
    let app = AppPublication(app: "files", version: "1", size: 100, sha256: "original", details: details,
      sections: [], builtIn: false, publisher: "studio", publishedBy: "author", functions: functions)
    var publication = AppCatalogPublication(apps: [app], owner: nil, at: 2)
    let initial = try await server.call(.appCatalogPublish, publication, answer: AppCatalogAnswer.self)
    #expect(initial.changed > 0)
    publication.at += 1
    let began = ContinuousClock.now
    let repeated = try await server.call(.appCatalogPublish, publication, answer: AppCatalogAnswer.self)
    print("Reopening a catalog of \(functions.count) functions took \(began.duration(to: .now))")
    #expect(repeated.changed == 0)
    publication.at += 1
    publication.apps[0].sha256 = "patched"
    publication.apps[0].functions = [functions[0]]
    let patched = try await server.call(.appCatalogPublish, publication, answer: AppCatalogAnswer.self)
    #expect(patched.changed > 0)
    let rows = try await server.change { run in
      try await HarmonyRows(run).all(AppFunctionRecord.self, where: [.equals("app", app.app)], limit: 2)
    }
    #expect(rows.map(\.function) == [functions[0].name])
    await harness.close()
  }
}
