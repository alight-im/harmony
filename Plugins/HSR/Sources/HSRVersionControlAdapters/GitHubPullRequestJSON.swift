/// The part of `gh pr view --json …` the GitHub adapter reads: GitHub's own
/// answer (an external wire contract).
struct GitHubPullRequestJSON: Decodable {
  struct Author: Decodable {
    var login: String
  }

  /// The pull request's GraphQL node id.
  var id: String
  var number: Int
  var title: String
  var body: String
  var author: Author
  var headRefOid: String
  var baseRefName: String
  var url: String

  static let fields = "id,number,title,body,author,headRefOid,baseRefName,url"
}

/// The pull request review the GitHub adapter posts
/// (`POST /repos/{owner}/{repo}/pulls/{number}/reviews`), as GitHub's API
/// reads it on standard input.
struct GitHubReviewBody: Encodable {
  struct Comment: Encodable {
    var path: String
    var line: Int
    var side = "RIGHT"
    var body: String
  }

  var commit_id: String
  /// `APPROVE`, `REQUEST_CHANGES` or `COMMENT`.
  var event: String
  var body: String
  var comments: [Comment]
}
