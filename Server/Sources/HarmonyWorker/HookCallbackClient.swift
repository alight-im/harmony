import Foundation
import HarmonyCore
#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Talks to the service that asked for a hook review (docs/HOOKS.md, The
/// pipeline for a hook review): reads the change's snapshot from it and
/// sends it the review's state and decision, with the capability it minted
/// for the revision. The caller's API is JSON over HTTPS: its contract, not
/// Harmony's.
struct HookCallbackClient: Sendable {
  let callback: HookCallback

  /// What a hook review reports to its caller.
  struct Result: Encodable, Sendable {
    var review: String
    var revision: String?
    /// `running`, `waiting`, `published` or `failed`.
    var state: String
    var waiting: String?
    var failure: String?
    var decision: ReviewDecision?
    var sessions: [String]?
  }

  /// The caller's answer to a result.
  struct Answer: Decodable, Sendable {
    /// `applied` or `superseded`.
    var outcome: String
  }

  /// The snapshot's URL: the callback's with `/review-snapshot` for its
  /// last `/harmony-review`.
  var snapshotURL: URL? {
    guard callback.url.hasSuffix("/harmony-review") else { return nil }
    return URL(string: String(callback.url.dropLast("/harmony-review".count)) + "/review-snapshot")
  }

  func snapshot() async throws(ReviewRefusal) -> ChangeSnapshot {
    guard let url = snapshotURL else { throw ReviewRefusal("The hook's callback \(callback.url) has no snapshot address.") }
    var request = URLRequest(url: url)
    request.setValue("Capability \(callback.capability)", forHTTPHeaderField: "Authorization")
    request.timeoutInterval = 120
    let data = try await send(request, what: "the snapshot")
    do {
      return try JSONDecoder().decode(ChangeSnapshot.self, from: data)
    } catch {
      throw ReviewRefusal("The caller's snapshot did not read: \(error)")
    }
  }

  func report(_ result: Result) async throws(ReviewRefusal) -> Answer {
    guard let url = URL(string: callback.url) else { throw ReviewRefusal("The hook's callback \(callback.url) is not a URL.") }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("Capability \(callback.capability)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 60
    do {
      request.httpBody = try JSONEncoder().encode(result)
    } catch {
      throw ReviewRefusal("The result did not encode: \(error)")
    }
    let data = try await send(request, what: "the result")
    do {
      return try JSONDecoder().decode(Answer.self, from: data)
    } catch {
      throw ReviewRefusal("The caller's answer did not read: \(error)")
    }
  }

  private func send(_ request: URLRequest, what: String) async throws(ReviewRefusal) -> Data {
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await URLSession.shared.data(for: request)
    } catch {
      throw ReviewRefusal("Sending \(what) to the caller failed: \(error)")
    }
    guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      throw ReviewRefusal("The caller answered \(what) with \(status): \(String(decoding: data.prefix(500), as: UTF8.self))")
    }
    return data
  }
}
