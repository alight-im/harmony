import AlightTokens
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Resolves only the server's configured signing authority. No URL from
/// an untrusted grant participates in the key lookup.
struct WorkKeys: AlightTokenKeyFetching {
  let issuer: String

  func fetchKeyListing() async throws -> String {
    guard let origin = URL(string: issuer), origin.scheme == "https", origin.host != nil else {
      throw AlightAccountTokenError.wrongIssuer
    }
    let url = origin.appending(path: "v1/keys")
    let request = URLRequest(url: url, timeoutInterval: 10)
    let (body, response) = try await URLSession.shared.data(for: request)
    guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200,
          body.count <= 65536, let listing = String(data: body, encoding: .utf8) else {
      throw AlightAccountTokenError.keysUnavailable
    }
    return listing
  }
}
