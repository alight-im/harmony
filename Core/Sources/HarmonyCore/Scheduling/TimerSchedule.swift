import Foundation

/// When a timer fires (docs/SCHEDULER.md, Schedules).
///
/// Stored as a document in `timers.schedule`; the fields a kind does not use
/// are nil.
public struct TimerSchedule: Codable, Sendable, Equatable {
  /// The kinds of schedule; new ones are new cases with their own fields.
  public enum Kind: String, Codable, Sendable, CaseIterable {
    case once
    case interval
    case daily
    case weekly
  }

  /// The shortest and longest `interval`, in minutes.
  public static let intervalMinutes: ClosedRange<Int64> = 5...44_640

  public var kind: Kind
  /// `once`: when, in milliseconds since 1970.
  public var at: Int64?
  /// `interval`: every how many minutes.
  public var every: Int64?
  /// `interval`: the first time, in milliseconds since 1970.
  public var start: Int64?
  /// `daily`, `weekly`: the wall-clock hour (0–23) and minute (0–59).
  public var hour: Int?
  public var minute: Int?
  /// `weekly`: the days, 1 = Monday … 7 = Sunday.
  public var weekdays: [Int]?
  /// An IANA time zone identifier, such as `Europe/Paris`.
  public var timeZone: String

  public init(
    kind: Kind, at: Int64? = nil, every: Int64? = nil, start: Int64? = nil, hour: Int? = nil, minute: Int? = nil,
    weekdays: [Int]? = nil, timeZone: String
  ) {
    self.kind = kind
    self.at = at
    self.every = every
    self.start = start
    self.hour = hour
    self.minute = minute
    self.weekdays = weekdays
    self.timeZone = timeZone
  }

  /// Runs once at `at`.
  public static func once(at: Int64, timeZone: String = "UTC") -> TimerSchedule {
    TimerSchedule(kind: .once, at: at, timeZone: timeZone)
  }

  /// Runs at `start`, then every `minutes` minutes.
  public static func every(_ minutes: Int64, from start: Int64, timeZone: String = "UTC") -> TimerSchedule {
    TimerSchedule(kind: .interval, every: minutes, start: start, timeZone: timeZone)
  }

  /// Runs every day at `hour`:`minute` in `timeZone`.
  public static func daily(hour: Int, minute: Int, timeZone: String) -> TimerSchedule {
    TimerSchedule(kind: .daily, hour: hour, minute: minute, timeZone: timeZone)
  }

  /// Runs on `weekdays` (1 = Monday) at `hour`:`minute` in `timeZone`.
  public static func weekly(_ weekdays: [Int], hour: Int, minute: Int, timeZone: String) -> TimerSchedule {
    TimerSchedule(kind: .weekly, hour: hour, minute: minute, weekdays: weekdays, timeZone: timeZone)
  }

  /// Checks the fields the kind needs, and only those.
  ///
  /// - Throws: ``TimerScheduleError`` naming what is wrong.
  public func validate() throws(TimerScheduleError) {
    guard TimeZone(identifier: timeZone) != nil else { throw TimerScheduleError.unknownTimeZone(timeZone) }
    switch kind {
    case .once:
      guard at != nil else { throw TimerScheduleError.onceWithoutTime }
      guard every == nil, start == nil, hour == nil, minute == nil, weekdays == nil else {
        throw TimerScheduleError.onceWithOtherFields
      }
    case .interval:
      guard let every, Self.intervalMinutes.contains(every) else {
        throw TimerScheduleError.intervalOutOfRange
      }
      guard start != nil else { throw TimerScheduleError.intervalWithoutStart }
      guard at == nil, hour == nil, minute == nil, weekdays == nil else {
        throw TimerScheduleError.intervalWithOtherFields
      }
    case .daily, .weekly:
      guard let hour, (0...23).contains(hour), let minute, (0...59).contains(minute) else {
        throw TimerScheduleError.timeOfDayOutOfRange
      }
      guard at == nil, every == nil, start == nil else { throw TimerScheduleError.timeOfDayWithOtherFields(kind) }
      if kind == .weekly {
        guard let weekdays, !weekdays.isEmpty, weekdays.allSatisfy((1...7).contains) else {
          throw TimerScheduleError.weekdaysOutOfRange
        }
      } else if weekdays != nil {
        throw TimerScheduleError.dailyWithWeekdays
      }
    }
  }

  /// The first time this schedule names strictly after `time` (milliseconds
  /// since 1970), or nil when it names none (a past `once`).
  public func next(after time: Int64) -> Int64? {
    switch kind {
    case .once:
      guard let at, at > time else { return nil }
      return at
    case .interval:
      guard let every, let start, every > 0 else { return nil }
      let step = every * 60_000
      guard time >= start else { return start }
      return start + ((time - start) / step + 1) * step
    case .daily, .weekly:
      guard let hour, let minute, let zone = TimeZone(identifier: timeZone) else { return nil }
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = zone
      let after = Date(timeIntervalSince1970: Double(time) / 1_000)
      let days: [Int?] = kind == .daily ? [nil] : (weekdays ?? []).map { Optional(($0 % 7) + 1) }
      let candidates = days.compactMap { weekday in
        calendar.nextDate(
          after: after, matching: DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday),
          matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward)
      }
      guard let next = candidates.min() else { return nil }
      return Int64((next.timeIntervalSince1970 * 1_000).rounded())
    }
  }

  /// The schedule in words, for logs: "Every day at 08:30 (Europe/Paris)".
  public var summary: String {
    let time = String(format: "%02d:%02d", hour ?? 0, minute ?? 0)
    switch kind {
    case .once:
      let date = Date(timeIntervalSince1970: Double(at ?? 0) / 1_000)
      return "Once at \(date.formatted(.iso8601))"
    case .interval:
      let minutes = every ?? 0
      return minutes % 60 == 0 ? "Every \(minutes / 60) hours" : "Every \(minutes) minutes"
    case .daily:
      return "Every day at \(time) (\(timeZone))"
    case .weekly:
      let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
      let days = (weekdays ?? []).sorted().map { names[$0 - 1] }.joined(separator: ", ")
      return "Every \(days) at \(time) (\(timeZone))"
    }
  }
}

/// Why a schedule is refused.
public enum TimerScheduleError: Error, Sendable, Equatable, CustomStringConvertible {
  case unknownTimeZone(String)
  case onceWithoutTime
  case onceWithOtherFields
  case intervalOutOfRange
  case intervalWithoutStart
  case intervalWithOtherFields
  case timeOfDayOutOfRange
  case timeOfDayWithOtherFields(TimerSchedule.Kind)
  case weekdaysOutOfRange
  case dailyWithWeekdays

  public var description: String {
    switch self {
    case .unknownTimeZone(let zone): "unknown time zone \(zone)"
    case .onceWithoutTime: "a once schedule needs at"
    case .onceWithOtherFields: "a once schedule has only at"
    case .intervalOutOfRange:
      "every must be \(TimerSchedule.intervalMinutes.lowerBound) to \(TimerSchedule.intervalMinutes.upperBound) minutes"
    case .intervalWithoutStart: "an interval schedule needs start"
    case .intervalWithOtherFields: "an interval schedule has only every and start"
    case .timeOfDayOutOfRange: "hour must be 0 to 23 and minute 0 to 59"
    case .timeOfDayWithOtherFields(let kind): "a \(kind.rawValue) schedule has only hour and minute"
    case .weekdaysOutOfRange: "weekdays must hold days from 1 (Monday) to 7 (Sunday)"
    case .dailyWithWeekdays: "a daily schedule has no weekdays"
    }
  }
}
