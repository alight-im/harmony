import Foundation
import ReplyStream

/// The events of one unfinished reply, on disk. Each is synced before anyone
/// is shown it, so a crash loses nothing a device has seen.
///
/// The file is records of `length (4) | checksum (4) | payload`. The first
/// payload is the account and reply; each later one is a ``ReplyFrame``. A
/// record a crash left half written ends the journal.
struct ReplyJournal {
  private let handle: FileHandle
  let file: URL

  static func create(in directory: URL, owner: String, reply: String) throws -> ReplyJournal {
    let file = directory.appending(path: "\(UUID().uuidString).reply")
    guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
      throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path])
    }
    let journal = ReplyJournal(handle: try FileHandle(forWritingTo: file), file: file)
    try journal.write([header(owner: owner, reply: reply)])
    // The file's name must survive a crash as well as its contents.
    let folder = try FileHandle(forReadingFrom: directory)
    try folder.synchronize()
    try folder.close()
    return journal
  }

  /// One synced write for all of `events`.
  func append(_ events: [ReplyEvent]) throws {
    try write(events.map { ReplyFrame.encode($0) })
  }

  func remove() throws {
    try handle.close()
    try FileManager.default.removeItem(at: file)
  }

  private func write(_ payloads: [Data]) throws {
    var records = Data()
    for payload in payloads {
      withUnsafeBytes(of: UInt32(payload.count).bigEndian) { records.append(contentsOf: $0) }
      withUnsafeBytes(of: Self.checksum(payload).bigEndian) { records.append(contentsOf: $0) }
      records.append(payload)
    }
    try handle.write(contentsOf: records)
    try handle.synchronize()
  }

  private static func header(owner: String, reply: String) -> Data {
    var data = Data()
    withUnsafeBytes(of: UInt32(owner.utf8.count).bigEndian) { data.append(contentsOf: $0) }
    data.append(contentsOf: owner.utf8)
    data.append(contentsOf: reply.utf8)
    return data
  }

  private static func checksum(_ data: Data) -> UInt32 {
    data.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 }
  }

  /// A journal a stopped process left, up to the last whole record. Nil when
  /// not even the header was written, so no device saw anything.
  static func read(_ file: URL) throws -> (owner: String, reply: String, events: [ReplyEvent])? {
    let data = try Data(contentsOf: file)
    var offset = 0
    var payloads: [Data] = []
    func number(at position: Int) -> UInt32 {
      data[position..<position + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }
    while data.count - offset >= 8 {
      let length = Int(number(at: offset))
      guard length <= data.count - offset - 8 else { break }
      let payload = Data(data[(offset + 8)..<(offset + 8 + length)])
      guard checksum(payload) == number(at: offset + 4) else { break }
      payloads.append(payload)
      offset += 8 + length
    }
    guard let header = payloads.first, header.count >= 4 else { return nil }
    let length = header.prefix(4).reduce(0) { $0 << 8 | Int($1) }
    guard length <= header.count - 4 else { return nil }
    var frames = Data(payloads.dropFirst().joined())
    return (
      String(decoding: header.dropFirst(4).prefix(length), as: UTF8.self),
      String(decoding: header.dropFirst(4 + length), as: UTF8.self),
      try ReplyFrame.decode(&frames))
  }
}
