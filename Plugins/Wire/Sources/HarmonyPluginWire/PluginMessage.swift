import Foundation
import Kten

/// What the host sends a plugin.
public enum PluginInbound: Codable, Hashable, Sendable {
  /// The first message: resolve and send the whole tree.
  case start(PluginEnvironment)
  case environment(PluginEnvironment)
  /// A tap, appear, disappear or task handle fired.
  case fire(handle: PluginHandle)
  /// A control's `write` handle, with the value the person entered.
  case write(handle: PluginHandle, value: PluginValue)
  /// Measures the transport: the plugin answers `pong` with `payload` bytes.
  case ping(id: Int, payload: Data, replyBytes: Int)
  /// The account's Alight pages, after `watchPages` and on every change.
  case pages([PluginPage])
  /// One App's durable values, after `watchAppData` and on every change.
  case appData([PluginAppData])
  /// The account's machines, after `watchMachines` and on every change
  /// (PLUGIN_ARCHITECTURE.md, From an App's UI: a control plane).
  case machines([PluginMachine])
  /// The answer to `callOnMachine` `call`: the HSR answer's bytes, or why
  /// the machine gave none.
  case callAnswer(call: String, answer: Data?, error: String?)
}

/// What a plugin sends the host.
public enum PluginOutbound: Codable, Hashable, Sendable {
  case tree(PluginNode)
  case patch(PluginPatch)
  case log(String)
  case pong(id: Int, payload: Data)
  /// Asks for the account's Alight pages, now and on every change.
  case watchPages
  /// Asks for this App's KwiftDB values, now and on every change.
  case watchAppData
  /// Creates or replaces a page.
  case savePage(PluginPage)
  case deletePage(id: String)
  /// Saves one durable value in this App's KwiftDB namespace.
  case saveAppData(PluginAppData)
  /// Deletes one durable value in this App's KwiftDB namespace.
  case deleteAppData(key: String)
  /// Ask AI: the host closes the App, starts a new chat mentioning it and,
  /// with `attachPage`, attaches that Alight page (ALIGHT.md, Ask AI).
  case ask(attachPage: String?)
  /// Toggles `style` on the selection of the editor named `editor`.
  case applyTextStyle(editor: String, style: PluginTextStyle)
  /// Dismisses the keyboard.
  case dismissKeyboard
  /// Asks for the account's machines, now and on every change.
  case watchMachines
  /// Runs one HSR host request (an operation of this App's own HSR plugin)
  /// on `machine`; the host answers `callAnswer` with the same `call`.
  case callOnMachine(call: String, machine: String, request: Data)
}

/// One of the account's machines, as an App's UI picks it.
public struct PluginMachine: Codable, Hashable, Sendable, Identifiable {
  /// The machine id `on:` names it by.
  public var machine: String
  public var name: String
  /// `macOS`, `linux` or `windows`.
  public var platform: String
  public var online: Bool
  public var id: String { machine }

  public init(machine: String, name: String, platform: String, online: Bool) {
    self.machine = machine
    self.name = name
    self.platform = platform
    self.online = online
  }
}

/// One opaque value in the current plugin app's KwiftDB namespace.
public struct PluginAppData: Codable, Hashable, Sendable, Identifiable {
  public var key: String
  public var value: Data
  public var updated: Int64
  public var id: String { key }

  public init(key: String, value: Data, updated: Int64) {
    self.key = key
    self.value = value
    self.updated = updated
  }
}

/// One of Harmony's pages, as an app reads and writes it (docs/PAGES.md).
public struct PluginPage: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  /// The page it sits under; nil at the top.
  public var parent: String?
  public var title: String
  public var icon: String?
  /// The page's typed blocks.
  public var blocks: [PluginPageBlock]
  /// Its position among its siblings, ascending.
  public var order: Double

  public init(id: String, parent: String? = nil, title: String, icon: String? = nil, blocks: [PluginPageBlock] = [], order: Double) {
    self.id = id
    self.parent = parent
    self.title = title
    self.icon = icon
    self.blocks = blocks
    self.order = order
  }
}

/// A value a control reports.
public enum PluginValue: Codable, Hashable, Sendable {
  case bool(Bool)
  case number(Double)
  case string(String)
}

/// What the plugin's views read from the host's environment.
public struct PluginEnvironment: Codable, Hashable, Sendable {
  public var appID: String
  public var isDark: Bool
  public var width: Double
  public var height: Double

  public init(appID: String = "", isDark: Bool, width: Double, height: Double) {
    self.appID = appID
    self.isDark = isDark
    self.width = width
    self.height = height
  }
}

/// The byte encoding of the messages: Kten's binary format.
public enum PluginCodec {
  public static func encode(_ message: some Encodable) throws -> Data {
    try KtenEncoder().encode(message)
  }

  public static func decode<Message: Decodable>(_ type: Message.Type, from data: Data) throws -> Message {
    try KtenDecoder().decode(type, from: data)
  }
}
