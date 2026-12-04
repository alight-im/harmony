import KwiftDB

/// What a person set in Harmony for one linked app (docs/LINKED_APPS.md,
/// Settings): how much of their limits it may use and the models they picked
/// by hand. These settings never authorize a request. ACS delegates access
/// to the calling service for a specific resource.
public struct LinkedAppSettingsRecord: Codable, Sendable, Equatable {
  /// The share an app has before the person moves the slider.
  public static let defaultUsageShare: Int64 = 25
  public static let usageShares: ClosedRange<Int64> = 0...100

  public var owner: String
  /// The linked app's id in Alight Account (`cairn`).
  public var app: String
  /// The most of each of the person's usage limits the app may use, in percent.
  public var usageShare: Int64
  /// The models the person picked, by feature and part. A part with no
  /// pick is chosen automatically.
  public var picks: [LinkedModelPick]
  /// The Work folder the app's work runs in; nil uses Code Review's.
  public var folder: String?
  public var updated: Int64

  public init(owner: String, app: String, usageShare: Int64 = LinkedAppSettingsRecord.defaultUsageShare, picks: [LinkedModelPick] = [], folder: String? = nil, updated: Int64) {
    self.owner = owner
    self.app = app
    self.usageShare = usageShare
    self.picks = picks
    self.folder = folder
    self.updated = updated
  }

  public func pick(feature: String, part: String) -> [ReviewerChoice]? {
    picks.first { $0.feature == feature && $0.part == part }.map(\.models)
  }
}

/// The models a person picked for one part of a linked app's feature, such
/// as Cairn's `review` and its `reviewers`.
public struct LinkedModelPick: Codable, Sendable, Hashable {
  public var feature: String
  public var part: String
  public var models: [ReviewerChoice]

  public init(feature: String, part: String, models: [ReviewerChoice]) {
    self.feature = feature
    self.part = part
    self.models = models
  }
}

extension LinkedAppSettingsRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = LinkedAppSettingsRecord
    public var owner: String
    public var app: String
    public init(owner: String, app: String) { self.owner = owner; self.app = app }
    public var values: [Value] { [.text(owner), .text(app)] }
  }
  public static var table: HarmonyTable { .linkedAppSettings }
  public var key: Key { Key(owner: owner, app: app) }
}

extension HarmonyColumns {
  static var linkedAppSettings: TableSchema {
    get throws {
      try TableSchema(
        name: HarmonyTable.linkedAppSettings.name,
        columns: [
          text("owner"), text("app"), number("usageShare"), list("picks", optional: false),
          text("folder", optional: true), number("updated"),
        ],
        primaryKey: ["owner", "app"]
      )
    }
  }
}
