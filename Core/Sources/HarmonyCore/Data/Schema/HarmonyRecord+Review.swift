import KwiftDB

extension ReviewSettingsRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = ReviewSettingsRecord
    public var owner: String
    public init(owner: String) { self.owner = owner }
    public var values: [Value] { [.text(owner)] }
  }
  public static var table: HarmonyTable { .reviewSettings }
  public var key: Key { Key(owner: owner) }
}

extension CodeReviewRecord: HarmonyRecord {
  public struct Key: HarmonyKey {
    public typealias Record = CodeReviewRecord
    public var owner: String
    public var review: String
    public init(owner: String, review: String) { self.owner = owner; self.review = review }
    public var values: [Value] { [.text(owner), .text(review)] }
  }
  public static var table: HarmonyTable { .codeReviews }
  public var key: Key { Key(owner: owner, review: review) }
}
