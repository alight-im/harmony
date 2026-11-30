import Foundation
import KwiftDB

/// `harmony-hook-review`: the review hook other Alight services call over a
/// hook session (docs/HOOKS.md).
enum HookMutations {
  /// The longest `hook` key accepted.
  static let longestHook = 200

  static let review = MutationFunction(name: HarmonyMutationName.hookReview.rawValue) { run, caller, arguments in
    let grant = try caller.hookGrant
    guard grant.scopes.contains(HookGrant.reviewScope) else {
      throw FunctionFailure.refused("hook-scope: the token does not grant \(HookGrant.reviewScope)")
    }
    let request = try Check.arguments(HookReviewRequest.self, from: arguments)
    guard !request.hook.isEmpty, request.hook.count <= longestHook else { throw FunctionFailure.refused("invalid hook") }
    try Check.id(request.review, "review")
    for (name, value) in [("system", request.system), ("repository", request.repository), ("change", request.change), ("revision", request.revision)] {
      guard !value.isEmpty, value.count <= ReviewMutations.longestName else { throw FunctionFailure.refused("invalid \(name)") }
    }
    guard request.system == grant.actor else {
      throw FunctionFailure.refused("hook-scope: \(grant.actor) cannot ask for reviews in \(request.system)")
    }
    guard grant.resource == "arn:alight:\(request.system):\(grant.organization ?? ""):repository/\(request.repository)" else {
      throw FunctionFailure.refused("hook-scope: the token is for \(grant.resource), not repository \(request.repository)")
    }
    guard request.callback.url.hasPrefix("https://") || request.callback.url.hasPrefix("http://localhost"),
          grant.callbackOrigins.contains(where: { request.callback.url.hasPrefix($0 + "/") }) else {
      throw FunctionFailure.refused("hook-callback: \(request.callback.url) is not one of \(grant.actor)'s registered origins")
    }
    guard !request.callback.capability.isEmpty, request.callback.capability.count <= 256 else {
      throw FunctionFailure.refused("hook-callback: invalid capability")
    }
    let owner = grant.owner
    let rows = HarmonyRows(run)

    // Idempotency: a hook seen before answers what it started, unchanged.
    if let seen = try await rows.find(HookRequestRecord.Key(owner: owner, hook: request.hook)) {
      let review = try await rows.find(CodeReviewRecord.Key(owner: owner, review: seen.review))
      return try Check.answer(HookReceipt(hook: seen.hook, review: seen.review, state: review?.state ?? .failed, duplicate: true))
    }

    // Supersede: a running review of an older revision of the same change
    // stops, so a quick second push does not pay for the first.
    let running = try await rows.all(CodeReviewRecord.self, where: [
      .equals("owner", owner), .equals("system", request.system), .equals("repository", request.repository),
      .equals("change", request.change),
    ]).filter { !$0.state.isFinal }
    for var older in running {
      older.state = .failed
      older.failure = "Superseded by revision \(request.revision)."
      older.updated = request.at
      try await rows.save(older)
    }

    let saved = try await rows.find(ReviewSettingsRecord.Key(owner: owner))
    let preferences = try await rows.find(PreferencesRecord.Key(owner: owner))
    guard let settings = saved ?? ReviewSettingsRecord.defaults(owner: owner, preferences: preferences) else {
      throw FunctionFailure.refused("no-review-settings: choose the review models in Harmony's Settings, Code Review, first")
    }
    guard let folder = settings.folder,
      try await rows.find(WorkFolderRecord.Key(owner: owner, folder: folder))?.device != nil
    else { throw FunctionFailure.refused("no-work-folder: choose a Work folder on a computer in Harmony's Settings, Code Review, first") }
    guard try await rows.find(CodeReviewRecord.Key(owner: owner, review: request.review)) == nil else {
      throw FunctionFailure.refused("review already exists")
    }
    var review = CodeReviewRecord(
      owner: owner, review: request.review, reference: request.reference, settings: settings, folder: folder, at: request.at)
    review.origin = HookOrigin(hook: request.hook, actor: grant.actor, subject: grant.subject, organization: grant.organization, seat: grant.seat)
    try await rows.save(review)
    try await rows.save(HookRequestRecord(
      owner: owner, hook: request.hook, actor: grant.actor, kind: "review", review: request.review,
      organization: grant.organization, seat: grant.seat, subject: grant.subject, callback: request.callback, at: request.at))
    return try Check.answer(HookReceipt(hook: request.hook, review: request.review, state: review.state, duplicate: false))
  }
}

/// `harmony-hooks`: the caller's newest hooks, without their callbacks.
enum HookQueries {
  static let listed = 50

  static let hooks = QueryFunction(name: HarmonyQueryName.hooks.rawValue) { run, caller, _ in
    let owner = try caller.owner
    let rows = try await HarmonyRows(run).all(
      HookRequestRecord.self, where: [.equals("owner", owner)],
      orderedBy: [Order(column: "at", direction: .descending)], limit: listed)
    return try Check.answer(rows.map(HookSummary.init))
  }
}

extension Caller {
  /// A hook session's grant (docs/HOOKS.md, Transport).
  ///
  /// - Throws: `FunctionFailure.refused` for any other session: an app's,
  ///   a tunnel's or none.
  public var hookGrant: HookGrant {
    get throws {
      guard case .document = identity else { throw FunctionFailure.refused("hook-scope: only a hook session can call this") }
      do {
        return try ValueDecoder().decode(HookGrant.self, from: identity)
      } catch {
        throw FunctionFailure.refused("hook-scope: the session's grant does not read: \(error)")
      }
    }
  }
}
