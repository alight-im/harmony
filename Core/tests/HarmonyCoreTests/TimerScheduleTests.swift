import Foundation
import HarmonyCore
import Testing

/// When timers fire next (docs/SCHEDULER.md, Schedules).
@Suite("Timer schedules")
struct TimerScheduleTests {
  /// Milliseconds since 1970 of a wall-clock time in `zone`.
  static func time(_ zone: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Int64 {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    return Int64(date.timeIntervalSince1970 * 1_000)
  }

  @Test func onceFiresOnlyAhead() {
    let schedule = TimerSchedule.once(at: 1_000)
    #expect(schedule.next(after: 999) == 1_000)
    #expect(schedule.next(after: 1_000) == nil)
  }

  @Test func intervalStepsFromItsStart() {
    let schedule = TimerSchedule.every(30, from: 60_000)
    #expect(schedule.next(after: 0) == 60_000)
    let second: Int64 = 60_000 + 1_800_000
    let third: Int64 = 60_000 + 3_600_000
    #expect(schedule.next(after: 60_000) == second)
    #expect(schedule.next(after: second + 1) == third)
  }

  @Test func dailyKeepsItsWallClockAcrossDaylightSaving() {
    let schedule = TimerSchedule.daily(hour: 8, minute: 30, timeZone: "Europe/Paris")
    // Paris moves its clocks forward on 2026-03-29.
    let before = Self.time("Europe/Paris", 2026, 3, 28, 9, 0)
    #expect(schedule.next(after: before) == Self.time("Europe/Paris", 2026, 3, 29, 8, 30))
    #expect(schedule.next(after: Self.time("Europe/Paris", 2026, 3, 29, 8, 0)) == Self.time("Europe/Paris", 2026, 3, 29, 8, 30))
  }

  @Test func aTimeTheGapSkipsFiresJustAfterIt() {
    // 02:30 does not exist in Paris on 2026-03-29: it fires at 03:00.
    let schedule = TimerSchedule.daily(hour: 2, minute: 30, timeZone: "Europe/Paris")
    let next = schedule.next(after: Self.time("Europe/Paris", 2026, 3, 29, 0, 0))
    #expect(next == Self.time("Europe/Paris", 2026, 3, 29, 3, 0))
  }

  @Test func weeklyPicksTheNearestDay() {
    // 2026-11-27 is a Friday.
    let schedule = TimerSchedule.weekly([1, 3], hour: 9, minute: 0, timeZone: "UTC")
    #expect(schedule.next(after: Self.time("UTC", 2026, 11, 27, 12, 0)) == Self.time("UTC", 2026, 11, 30, 9, 0))
    #expect(schedule.next(after: Self.time("UTC", 2026, 11, 30, 9, 0)) == Self.time("UTC", 2026, 12, 2, 9, 0))
  }

  @Test(arguments: [
    (TimerSchedule(kind: .interval, every: 2, start: 0, timeZone: "UTC"), "every must be"),
    (TimerSchedule(kind: .daily, hour: 24, minute: 0, timeZone: "UTC"), "hour must be"),
    (TimerSchedule(kind: .weekly, hour: 1, minute: 0, weekdays: [0], timeZone: "UTC"), "weekdays"),
    (TimerSchedule(kind: .once, at: 1, timeZone: "Mars/Olympus"), "unknown time zone"),
    (TimerSchedule(kind: .once, at: 1, hour: 3, timeZone: "UTC"), "only at"),
  ])
  func invalidSchedulesAreRefused(schedule: TimerSchedule, reason: String) {
    #expect { try schedule.validate() } throws: { "\($0)".contains(reason) }
  }
}
