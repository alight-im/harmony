import HarmonyCore

/// The computer whose logins serve a model request, or why there is none
/// (docs/DATA.md, Model logins; Model requests through the tunnel).
public enum ModelLoginRoute: Sendable, Equatable {
  /// The request uses the logins this computer holds; nil for a request
  /// with no conversation, which may use any login, each on its holder.
  case through(ModelLoginComputer?)
  /// The conversation's computer cannot send it, and every machine that
  /// holds a login of the provider is offline: their names, most recently
  /// seen first.
  case holdersOffline([String])
  /// The conversation's computer cannot send it, and none of the account's
  /// machines holds a login of the provider. `cloud` is the conversation's
  /// computer when it is Cloud, so the message can say Cloud holds none.
  case noHolder(cloud: Bool)

  /// The route for `conversation`'s requests to `provider`.
  ///
  /// A conversation on one of the person's machines goes through that
  /// machine, whatever it holds. A conversation on Cloud goes through Cloud
  /// when this server makes Cloud computers and Cloud holds a login of the
  /// provider; otherwise through the machine ``ModelLoginSender`` chooses,
  /// while Cloud (when there is one) still runs the tools.
  public static func of(
    _ conversation: ConversationRecord, provider: ModelLoginProvider, logins: [ModelLoginRecord],
    devices: [TunnelDeviceRecord], offersCloud: Bool, now: Int64
  ) -> ModelLoginRoute {
    let computer = ModelLoginComputer.of(conversation, devices: devices)
    guard case .cloud = computer else { return .through(computer) }
    let ofProvider = logins.filter { $0.provider == provider }
    if offersCloud, !ModelLoginHolding.eligible(ofProvider, on: computer).isEmpty { return .through(computer) }
    let recorded = conversation.login(for: provider)
    switch ModelLoginSender.choose(
      provider: provider, logins: ofProvider, devices: devices, recorded: recorded, now: now)
    {
    case .machine(let machine): return .through(.device(machine.device, name: machine.name))
    case .holdersOffline(let names): return .holdersOffline(names)
    case .noHolder: return .noHolder(cloud: offersCloud)
    }
  }
}
