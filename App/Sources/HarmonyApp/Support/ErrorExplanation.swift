import Foundation
import Logging

/// The sentence a person reads about `error`: what happened and what to do.
/// The error itself goes to the log, where its details belong.
///
/// Use it where an error is caught. A view that draws a failure its model
/// already caught uses ``explanation(of:)``, which logs nothing.
func explain(_ error: any Error, file: String = #fileID, line: UInt = #line) -> String {
  explanationLogger.error("shown to the person", metadata: ["error": "\(error)", "at": "\(file):\(line)"])
  return explanation(of: error)
}

/// The sentence for `error`, without logging it.
func explanation(of error: any Error) -> String {
  if let written = (error as? any LocalizedError)?.errorDescription { return written }
  if error is CancellationError { return "It was stopped before it finished." }
  if let network = error as? URLError { return explanation(ofNetwork: network.code) }
  if let file = error as? CocoaError { return explanation(ofFile: file.code) }
  return "Harmony has no advice for this problem yet. Try again, and shake the device to report it if it returns."
}

private let explanationLogger = Logger(label: "harmony.failures")

private func explanation(ofNetwork code: URLError.Code) -> String {
  switch code {
  case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
    "This device is offline. Connect to the internet, then try again."
  case .timedOut, .networkConnectionLost:
    "The connection was lost before the answer arrived. Try again."
  case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
    "The server can't be reached. Check your connection, then try again in a moment."
  case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
    .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
    "The server's identity can't be verified. Check this device's date and network, then try again."
  case .userAuthenticationRequired:
    "Sign in again, then try again."
  case .cancelled:
    "It was stopped before it finished."
  default:
    "The server's answer can't be used (network code \(code.rawValue)). Try again in a moment."
  }
}

private func explanation(ofFile code: CocoaError.Code) -> String {
  switch code {
  case .fileNoSuchFile, .fileReadNoSuchFile:
    "The file is no longer there. Choose it again."
  case .fileReadNoPermission, .fileWriteNoPermission:
    "Harmony isn't allowed to use this file. Choose it again, or allow access in Settings."
  case .fileWriteOutOfSpace:
    "This device is out of storage. Free some space, then try again."
  case .fileReadTooLarge:
    "The file is too large to open."
  case .fileReadCorruptFile, .propertyListReadCorrupt, .coderReadCorrupt:
    "The file is damaged and can't be read."
  case .userCancelled:
    "It was stopped before it finished."
  default:
    "The file can't be used (file code \(code.rawValue)). Try again, or choose another one."
  }
}
