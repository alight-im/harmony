#if canImport(ACSSDK) && (os(macOS) || os(Linux))
import ACSSDK
import Foundation

extension ACSOperations {
  /// ACS's rollout report as HSR answers it (``HarmonyHSR/HSRACSReport``):
  /// the time as ISO 8601 text, since Kten writes a `Date` as a number.
  struct ReportAnswer: Encodable {
    let machine: String
    let component: String
    let release: String
    let state: String
    let detail: String?
    let updated: String

    init(_ report: ACS.Report) {
      machine = report.machine
      component = report.component
      release = report.release
      state = report.state
      detail = report.detail
      updated = report.updated.ISO8601Format()
    }
  }

  /// ACS's log page as HSR answers it (``HarmonyHSR/HSRACSLogPage``): each
  /// event's time as ISO 8601 text, since Kten writes a `Date` as a number.
  struct LogPageAnswer: Encodable {
    struct Event: Encodable {
      let seq: Int
      let at: String
      let line: String
    }

    let events: [Event]
    let next: Int

    init(_ page: ACS.LogPage) {
      events = page.events.map { Event(seq: $0.seq, at: $0.at.ISO8601Format(), line: $0.line) }
      next = page.next
    }
  }
}
#endif
