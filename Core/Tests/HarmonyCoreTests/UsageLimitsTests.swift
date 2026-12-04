import HarmonyCore
import Testing

struct UsageLimitsTests {
  private func account() -> ModelLoginRecord {
    ModelLoginRecord(owner: "owner", login: "personal", provider: .claude, email: "", order: 0,
                     access: "", refresh: "", expires: 0, created: 0, updated: 0)
  }

  @Test func claudeLimitsFollowTheRequestedFamily() {
    var login = account()
    let opus = "claude-opus-5-5"
    let fable = "claude-fable-5-2"
    login.limited = 9_000
    login.windows = [
      LoginUsageWindow(name: "7d_fable", used: 101, resets: 8_000),
      LoginUsageWindow(name: "7d_opus", used: 23, resets: 9_000)
    ]
    #expect(login.isOutOfUsage(at: 1, model: fable))
    #expect(login.usageReturns(after: 1, model: fable) == 8_000)
    #expect(!login.isOutOfUsage(at: 1, model: opus))
    #expect(!login.isOutOfUsage(at: 1))
    #expect(login.usageReturns(after: 1, model: opus) == nil)
    login.windows?.append(LoginUsageWindow(name: "5h", used: 100, resets: 3_000))
    #expect(login.isOutOfUsage(at: 1, model: opus))
    #expect(login.usageReturns(after: 1, model: opus) == 3_000)
    #expect(!login.isOutOfUsage(at: 3_000, model: opus))
    #expect(!login.isOutOfUsage(at: 8_000, model: fable))
    login.provider = .openai
    #expect(login.isOutOfUsage(at: 8_000, model: "gpt"))
  }

  @Test func unrelatedWindowsDoNotBlockRequestsOrMaskSharedWindows() {
    var login = account()
    login.windows = [
      LoginUsageWindow(name: "7d-OPUS", used: 100, resets: 5_000),
      LoginUsageWindow(name: "7d_sonnet", used: 100, resets: 4_000)
    ]
    #expect(login.isOutOfUsage(at: 1, model: "claude-opus-5-5"))
    #expect(!login.isOutOfUsage(at: 1, model: "claude-fable-5-2"))
    login.windows?.append(LoginUsageWindow(name: "7d", used: 100, resets: 2_000))
    #expect(login.isOutOfUsage(at: 1, model: "claude-fable-5-2"))
    #expect(login.usageReturns(after: 1, model: "claude-opus-5-5") == 5_000)
    #expect(login.usageReturns(after: 1, model: "claude-fable-5-2") == 2_000)
  }

  @Test func aWindowOfOneFamilysOwnSaysWhichFamily() {
    let families = ["5h", "7d", "7d_oi", "7d-OPUS", "7d_sonnet", "primary"].map {
      LoginUsageWindow(name: $0, used: 0).modelFamily
    }
    #expect(families == [nil, nil, "fable", "opus", "sonnet", nil])
  }

  @Test func quotaSelectionAtScale() {
    var login = account()
    login.windows = [LoginUsageWindow(name: "7d_fable", used: 100, resets: 8_000),
                     LoginUsageWindow(name: "5h", used: 12, resets: 2_000)]
    var blocked = 0
    let elapsed = ContinuousClock().measure {
      for index in 0..<10_000 {
        let model = index.isMultiple(of: 2) ? "claude-opus-5-5" : "claude-fable-5-2"
        if login.isOutOfUsage(at: 1, model: model) { blocked += 1 }
      }
    }
    #expect(blocked == 5_000)
    print("Quota selection for 10,000 requests: \(elapsed)")
  }
}
