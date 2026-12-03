import Foundation

/// A throwaway certificate authority and a `localhost` certificate it
/// signed, made with `openssl` in a folder of the test's own: the
/// replicated-group tests need TLS on loopback, and a private key is never
/// kept in the repository.
struct LoopbackCertificates: Sendable {
  /// The `localhost` certificate (PEM).
  let chain: URL
  /// Its private key (PEM).
  let privateKey: URL
  /// The authority that signed it, for the members to trust (PEM).
  let root: URL

  /// Why the certificates couldn't be made.
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  /// Makes the authority and the `localhost` certificate under `directory`.
  static func make(in directory: URL) async throws -> LoopbackCertificates {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let rootKey = directory.appending(path: "loopback-root-key.pem")
    let root = directory.appending(path: "loopback-root.pem")
    let privateKey = directory.appending(path: "loopback-key.pem")
    let request = directory.appending(path: "loopback.csr")
    let chain = directory.appending(path: "loopback-chain.pem")
    let extensions = directory.appending(path: "loopback.ext")
    try Data(
      """
      basicConstraints=CA:FALSE
      keyUsage=digitalSignature
      extendedKeyUsage=serverAuth,clientAuth
      subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1
      """.utf8
    ).write(to: extensions)

    try await openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", rootKey.path])
    try await openssl([
      "req", "-x509", "-new", "-key", rootKey.path, "-sha256", "-days", "2",
      "-subj", "/CN=Harmony test loopback root",
      "-addext", "basicConstraints=critical,CA:TRUE",
      "-addext", "keyUsage=critical,keyCertSign,cRLSign",
      "-out", root.path,
    ])
    try await openssl(["ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", privateKey.path])
    try await openssl([
      "req", "-new", "-key", privateKey.path, "-subj", "/CN=localhost", "-out", request.path,
    ])
    try await openssl([
      "x509", "-req", "-in", request.path, "-CA", root.path, "-CAkey", rootKey.path,
      "-CAcreateserial", "-days", "2", "-sha256", "-extfile", extensions.path, "-out", chain.path,
    ])
    return LoopbackCertificates(chain: chain, privateKey: privateKey, root: root)
  }

  /// Runs `openssl` with `arguments`, throwing with its output on failure.
  private static func openssl(_ arguments: [String]) async throws {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/env")
    process.arguments = ["openssl"] + arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    let status: Int32 = try await withCheckedThrowingContinuation { continuation in
      process.terminationHandler = { finished in continuation.resume(returning: finished.terminationStatus) }
      do {
        try process.run()
      } catch {
        process.terminationHandler = nil
        continuation.resume(throwing: error)
      }
    }
    guard status == 0 else {
      let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
      throw Failure(description: "openssl \(arguments.first ?? "") failed (\(status)): \(text)")
    }
  }
}
