import HarmonyCore

/// Which of the account's own computers sends a model request when the
/// conversation's computer cannot: a conversation on Cloud while Cloud holds
/// no login of the provider, or while this server makes no Cloud computers
/// (docs/DATA.md, Model logins; Model requests through the tunnel).
///
/// The sender is one of the person's machines that holds a login of the
/// provider and is online. The choice is deterministic: the machine that last served the
/// conversation with this provider while it still holds that login and is
/// online, else the online holder seen most recently (ties by device id).
public enum ModelLoginSender {
  /// The outcome of choosing a sender.
  public enum Choice: Sendable, Equatable {
    /// This machine sends the request, with the logins it holds.
    case machine(TunnelDeviceRecord)
    /// Machines hold logins of the provider, but none is online: their
    /// names, most recently seen first.
    case holdersOffline([String])
    /// None of the account's machines holds a login of the provider.
    case noHolder
  }

  /// Chooses the machine that sends `provider`'s requests for a conversation
  /// that cannot send them from its own computer.
  ///
  /// - Parameters:
  ///   - provider: The provider of the model; nil for any login (picking a
  ///     machine before the model is known).
  ///   - logins: The account's logins, of every provider.
  ///   - devices: The account's computers, Cloud included (never chosen).
  ///   - recorded: The login the conversation last used with `provider`
  ///     (`conversations.logins`), if any.
  ///   - now: Milliseconds since 1970, to tell who is online.
  public static func choose(
    provider: ModelLoginProvider?, logins: [ModelLoginRecord], devices: [TunnelDeviceRecord],
    recorded: String?, now: Int64
  ) -> Choice {
    let machines = devices.filter { !$0.isCloud }
    let relevant = logins.filter { provider == nil || $0.provider == provider }
    var holders = machines.filter { machine in relevant.contains { $0.holder == machine.device } }
    // A login linked before holders is taken by the first machine that uses
    // it (``ModelLoginHolding/taken(_:by:)``): every machine can hold it.
    if holders.isEmpty, relevant.contains(where: { $0.holder == nil }) {
      holders = machines
    }
    guard !holders.isEmpty else { return .noHolder }
    let byRecency = holders.sorted { ($0.seen ?? .min, $1.device) > ($1.seen ?? .min, $0.device) }
    let online = byRecency.filter { $0.isOnline(at: now) }
    guard let newest = online.first else { return .holdersOffline(byRecency.map(\.name)) }
    if let recorded, let login = relevant.first(where: { $0.login == recorded }), let holder = login.holder,
      let last = online.first(where: { $0.device == holder })
    {
      return .machine(last)
    }
    return .machine(newest)
  }

  /// What a reply says when the machines that hold `provider`'s logins are
  /// all offline.
  public static func holdersOffline(_ provider: ModelLoginProvider, names: [String]) -> String {
    let list = ListFormatting.and(names)
    let them = names.count == 1 ? "it" : "one of them"
    let are = names.count == 1 ? "is" : "are"
    return
      "Your \(provider.title) login is on \(list), which \(are) offline: model requests go through the computer that "
      + "holds the login. Open Harmony on \(them), or check its tunnel."
  }

  /// What a reply says when none of the person's machines holds a login of
  /// `provider` and Cloud cannot serve it either.
  public static func noHolder(_ provider: ModelLoginProvider, cloudOffered: Bool) -> String {
    let cloud = cloudOffered ? " or in Cloud" : ""
    return
      "None of your computers holds a \(provider.title) login. Sign in to \(provider.title) on one of your computers\(cloud): "
      + "in Settings > Model logins, add a \(provider.title) login for that computer, or run "
      + "`harmony logins add \(provider.rawValue) --computer \"<name>\"`."
  }
}

/// Joins names the way a sentence lists them.
enum ListFormatting {
  /// "A", "A and B", "A, B and C".
  static func and(_ names: [String]) -> String {
    switch names.count {
    case 0: ""
    case 1: names[0]
    default: names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
  }
}
