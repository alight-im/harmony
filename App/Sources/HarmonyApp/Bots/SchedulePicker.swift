import Foundation
import HarmonyCore
import SwiftUI

/// Local editing state. An existing timer retains its original time zone.
struct ScheduleDraft {
  var kind: TimerSchedule.Kind?
  var date: Date
  var minutes: Int64
  var weekdays: Set<Int>
  let zone: TimeZone

  init(_ schedule: TimerSchedule?) {
    kind = schedule?.kind
    let timeZone = schedule.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current
    zone = timeZone
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    if let timestamp = schedule?.at ?? schedule?.start {
      date = Date(timeIntervalSince1970: Double(timestamp) / 1000)
    } else if let hour = schedule?.hour, let minute = schedule?.minute {
      date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now
    } else {
      date = Date().addingTimeInterval(3600)
    }
    minutes = schedule?.every ?? 60
    weekdays = Set(schedule?.weekdays ?? [1])
  }

  var value: TimerSchedule? {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let hour = calendar.component(.hour, from: date)
    let minute = calendar.component(.minute, from: date)
    let instant = Int64(date.timeIntervalSince1970 * 1000)
    switch kind {
    case nil: return nil
    case .once: return .once(at: instant, timeZone: zone.identifier)
    case .interval: return .every(minutes, from: instant, timeZone: zone.identifier)
    case .daily: return .daily(hour: hour, minute: minute, timeZone: zone.identifier)
    case .weekly: return .weekly(weekdays.sorted(), hour: hour, minute: minute, timeZone: zone.identifier)
    }
  }
}

struct SchedulePicker: View {
  @Binding var schedule: ScheduleDraft

  var body: some View {
    Section("Schedule") {
      Picker("Repeat", selection: $schedule.kind) {
        Text("Off").tag(TimerSchedule.Kind?.none)
        Text("Once").tag(TimerSchedule.Kind?.some(.once))
        Text("At Intervals").tag(TimerSchedule.Kind?.some(.interval))
        Text("Daily").tag(TimerSchedule.Kind?.some(.daily))
        Text("Weekly").tag(TimerSchedule.Kind?.some(.weekly))
      }
      if let kind = schedule.kind {
        DatePicker(kind == .interval ? "Starts" : "Time", selection: $schedule.date,
          displayedComponents: kind == .once || kind == .interval ? [.date, .hourAndMinute] : [.hourAndMinute])
          .environment(\.timeZone, schedule.zone)
        if kind == .interval {
          TextField("Minutes", value: $schedule.minutes, format: .number)
        }
        if kind == .weekly {
          ForEach(1...7, id: \.self) { day in
            Toggle(Calendar.current.weekdaySymbols[day % 7], isOn: Binding(
              get: { schedule.weekdays.contains(day) },
              set: { on in
                if on { schedule.weekdays.insert(day) } else { schedule.weekdays.remove(day) }
              }))
          }
        }
        Text(schedule.zone.identifier).font(.footnote).foregroundStyle(.secondary)
      }
    }
  }
}
