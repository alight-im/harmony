/// Which of the account's models a background job is running on
/// (docs/DATA.md, Background and fallback models).
///
/// A background job runs on the background model (`preferences.backgroundModel`).
/// When it fails there, it runs once more on the fallback model
/// (`preferences.fallbackModel`), and this task-local tells the job's model
/// lookups to use it.
enum BackgroundModelChoice: Sendable {
  case background
  case fallback

  @TaskLocal static var current: BackgroundModelChoice = .background
}
