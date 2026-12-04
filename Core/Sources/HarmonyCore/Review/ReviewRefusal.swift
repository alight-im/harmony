import Foundation

/// Why a review, or a step of one, cannot go on. Each case's ``reason`` is
/// the text a person reads.
public enum ReviewRefusal: Error, Sendable, Equatable, CustomStringConvertible, LocalizedError {
  case noRevision
  case noFiles
  case tooManyFiles(Int)
  case patchesTooLarge(bytes: Int)
  case fileListedTwice(String)
  case unusablePath(String)
  case noSnapshotAddress(callback: String)
  case callbackNotURL(String)
  case snapshotUnreadable(underlying: String)
  case resultNotEncoded(underlying: String)
  case callerAnswerUnreadable(underlying: String)
  case notSent(what: String, underlying: String)
  case callerRefused(what: String, status: Int, answer: String)
  case notAnHSRAnswer(beginning: String)
  case hsrAnswerUnreadable(underlying: String)
  case adapterError(String)
  case adapterAnsweredNothing
  case adapterAnswerUnreadable(type: String, underlying: String)
  case otherChange(label: String)
  case workFolderGone

  public var reason: String {
    switch self {
    case .noRevision: "The change has no revision."
    case .noFiles: "The change touches no file."
    case .tooManyFiles(let count):
      "The change is too large to review: \(count) files (at most \(ChangeSnapshot.maximumFiles))."
    case .patchesTooLarge(let bytes): "The change is too large to review: \(bytes) bytes of patches (at most 4 MiB)."
    case .fileListedTwice(let path): "The change lists \(path) twice."
    case .unusablePath(let path): "The change names a path a review cannot use: \(path)"
    case .noSnapshotAddress(let callback): "The hook's callback \(callback) has no snapshot address."
    case .callbackNotURL(let callback): "The hook's callback \(callback) is not a URL."
    case .snapshotUnreadable(let underlying): "The caller's snapshot did not read: \(underlying)"
    case .resultNotEncoded(let underlying): "The result did not encode: \(underlying)"
    case .callerAnswerUnreadable(let underlying): "The caller's answer did not read: \(underlying)"
    case .notSent(let what, let underlying): "Sending \(what) to the caller failed: \(underlying)"
    case .callerRefused(let what, let status, let answer): "The caller answered \(what) with \(status): \(answer)"
    case .notAnHSRAnswer(let beginning): "The computer answered something that is not an HSR answer: \(beginning)"
    case .hsrAnswerUnreadable(let underlying): "The computer's HSR answer could not be read: \(underlying)"
    case .adapterError(let message): message
    case .adapterAnsweredNothing: "The adapter answered nothing."
    case .adapterAnswerUnreadable(let type, let underlying):
      "The adapter's answer could not be read as \(type): \(underlying)"
    case .otherChange(let label): "The adapter answered another change: \(label)."
    case .workFolderGone: "The review's Work folder is gone."
    }
  }

  public var description: String { reason }
  public var errorDescription: String? { reason }
}
