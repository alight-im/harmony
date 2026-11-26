import Foundation
@_spi(KiosRemote) import KSwiftUICore
import HarmonyPluginWire

/// Runs a plugin's root view: resolves it, answers each message from the
/// host, and sends back the tree and then patches.
///
/// One runtime per plugin instance. In Wasm, `HarmonyPlugin.run` owns it and
/// connects it to the host; tests drive it directly.
@MainActor
public final class PluginRuntime<Content: View> {
  private let archiver: _ViewArchiver<Content>
  private var tree: PluginNode?
  private var handles: [Int: _HandleRef] = [:]

  public init(_ content: Content) {
    archiver = _ViewArchiver(content: content)
  }

  /// Handles one message from the host and returns what to send back.
  public func receive(_ message: PluginInbound) -> [PluginOutbound] {
    let replies = handle(message)
    return HarmonyOutbox.drain() + replies
  }

  private func handle(_ message: PluginInbound) -> [PluginOutbound] {
    switch message {
    case .start(let environment):
      apply(environment)
      archiver.resolve()
      tree = nil
      return [.tree(convert())]
    case .environment(let environment):
      apply(environment)
      return refresh()
    case .fire(let handle):
      guard let ref = handles[handle.id] else { return [] }
      archiver.handles.fire(ref)
      return refresh()
    case .write(let handle, let value):
      guard let ref = handles[handle.id] else { return [] }
      archiver.handles.fire(ref, writing: Self.remote(value))
      return refresh()
    case .ping(let id, _, let replyBytes):
      return [.pong(id: id, payload: Data(count: replyBytes))]
    case .pages(let pages):
      HarmonyPages.receive(pages)
      return refresh()
    case .appData(let values):
      HarmonyAppData.receive(values)
      return refresh()
    case .machines(let machines):
      HarmonyMachines.receive(machines)
      return refresh()
    case .callAnswer(let call, let answer, let error):
      HarmonyApp.receive(call: call, answer: answer, error: error)
      return refresh()
    }
  }

  /// Resolves again and returns the patch from the tree the host holds, or nothing when nothing changed.
  private func refresh() -> [PluginOutbound] {
    let kiosPatch = archiver.update()
    guard let previous = tree else { return [.tree(convert())] }
    let next = convert()
    let patch = previous.patch(to: next, animation: kiosPatch.disablesAnimations ? nil : kiosPatch.animation.flatMap(Self.animation))
    return patch.isEmpty ? [] : [.patch(patch)]
  }

  private func convert() -> PluginNode {
    guard let archive = archiver.archive else { return PluginNode(key: .index(0), kind: .group) }
    var conversion = ArchiveConversion()
    let node = conversion.node(archive.root)
    handles = conversion.handles
    tree = node
    return node
  }

  private func apply(_ environment: PluginEnvironment) {
    HarmonyHelper.setAppID(environment.appID)
    HarmonyApp.setAppID(environment.appID)
    archiver.environment.colorScheme = environment.isDark ? .dark : .light
  }

  private static func remote(_ value: PluginValue) -> _RemoteValue {
    switch value {
    case .bool(let bool): .bool(bool)
    case .number(let number): .number(number)
    case .string(let string): .string(string)
    }
  }

  private static func animation(_ twin: _AnimationTwin) -> PluginAnimation {
    switch twin.curve {
    case .fluidSpring(let response, let dampingFraction, _, _), .interactiveSpring(let response, let dampingFraction, _):
      .spring(response: response, dampingFraction: dampingFraction)
    case .spring(let mass, let stiffness, let damping, _):
      // Response and damping fraction of a mass-spring system.
      .spring(response: 2 * .pi * (mass / stiffness).squareRoot(), dampingFraction: damping / (2 * (stiffness * mass).squareRoot()))
    case .bezier(_, _, _, _, let duration): .easeInOut(duration: duration)
    case .unitCurve(let kind, let duration):
      switch kind {
      case .linear: .linear(duration: duration)
      case .circularIn: .easeIn(duration: duration)
      case .circularOut: .easeOut(duration: duration)
      case .circularInOut, .bezier: .easeInOut(duration: duration)
      }
    case .defaultAnimation: .default
    }
  }
}
