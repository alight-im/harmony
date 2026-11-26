import Foundation

/// `hsr-icu-data`: makes the English-only ICU data HSR scripts link instead of
/// the WebAssembly Swift SDK's full 34 MB package (ScriptSupport/HSRICUData).
///
///     llvm-ar x lib_FoundationICU.a icu_packaged_data.cpp.obj
///     llvm-objcopy --dump-section=DATA=icu-data-section.bin icu_packaged_data.cpp.obj /dev/null
///     hsr-icu-data icu-data-section.bin ScriptSupport/HSRICUData/HSRICUData.c
///
/// It reads the object's data section (one segment holding ICU's common data
/// package), keeps the root and English locales and every item that is not
/// per-locale, and writes the smaller package as a C array named like ICU's
/// entry point, so the linker takes it instead of the archive's.
enum ICUDataCommand {
  static func run(_ arguments: [String]) throws {
    guard arguments.count == 2 else { throw ICUDataError.usage }
    let section = try Data(contentsOf: URL(filePath: arguments[0]))
    let package = try WasmDataSegment.bytes(in: section)
    let common = try ICUCommonData(package)
    let kept = common.items.filter { ICUDataFilter.keeps($0.name) }
    let packed = common.repacked(with: kept)
    let symbol = "icudt\(common.majorVersion)_dat"
    try CArray.source(symbol: symbol, bytes: packed, items: kept.count, of: common.items.count)
      .write(to: URL(filePath: arguments[1]), atomically: true, encoding: .utf8)
    print("\(symbol): kept \(kept.count) of \(common.items.count) items, \(packed.count) of \(package.count) bytes")
  }
}

/// The bytes of the one data segment of a WebAssembly object's DATA section.
enum WasmDataSegment {
  static func bytes(in section: Data) throws -> Data {
    var reader = LEBReader(section)
    guard try reader.unsigned() == 1 else { throw ICUDataError.notOneSegment }
    let flags = try reader.unsigned()
    guard flags == 0 else { throw ICUDataError.unsupportedSegment(flags) }
    // The offset: `i32.const <n>` then `end`.
    guard reader.byte() == 0x41 else { throw ICUDataError.unsupportedSegment(flags) }
    _ = try reader.signed()
    guard reader.byte() == 0x0b else { throw ICUDataError.unsupportedSegment(flags) }
    let size = Int(try reader.unsigned())
    guard reader.offset + size <= section.count else { throw ICUDataError.truncated }
    return section.subdata(in: (section.startIndex + reader.offset)..<(section.startIndex + reader.offset + size))
  }
}

/// Reads LEB128 numbers and bytes from the front of some data.
struct LEBReader {
  let data: Data
  var offset = 0

  init(_ data: Data) { self.data = data }

  mutating func byte() -> UInt8? {
    guard offset < data.count else { return nil }
    defer { offset += 1 }
    return data[data.startIndex + offset]
  }

  mutating func unsigned() throws -> UInt64 {
    var result: UInt64 = 0
    var shift: UInt64 = 0
    while true {
      guard let byte = byte() else { throw ICUDataError.truncated }
      result |= UInt64(byte & 0x7f) << shift
      if byte & 0x80 == 0 { return result }
      shift += 7
    }
  }

  mutating func signed() throws -> Int64 {
    var result: Int64 = 0
    var shift: Int64 = 0
    var byte: UInt8 = 0
    repeat {
      guard let next = self.byte() else { throw ICUDataError.truncated }
      byte = next
      result |= Int64(byte & 0x7f) << shift
      shift += 7
    } while byte & 0x80 != 0
    if shift < 64, byte & 0x40 != 0 { result |= -(1 << shift) }
    return result
  }
}

/// An ICU common data package ("CmnD"): a header, then a table of contents
/// of (name offset, data offset) pairs, both from the table's start, then
/// the names and the items.
struct ICUCommonData {
  struct Item {
    var name: String
    var bytes: Data
  }

  let header: Data
  let items: [Item]

  /// ICU's major version, from the package's item names (`icudt76l/…`).
  var majorVersion: String {
    let prefix = items.first?.name.prefix { $0 != "/" } ?? "icudt"
    return String(prefix.dropFirst("icudt".count).prefix { $0.isNumber })
  }

  init(_ package: Data) throws {
    func u16(_ at: Int) -> Int { Int(package[package.startIndex + at]) | Int(package[package.startIndex + at + 1]) << 8 }
    func u32(_ at: Int) -> Int {
      (0..<4).reduce(0) { $0 | Int(package[package.startIndex + at + $1]) << (8 * $1) }
    }
    guard package.count > 32, package[package.startIndex + 2] == 0xda, package[package.startIndex + 3] == 0x27 else {
      throw ICUDataError.notICUData
    }
    let headerSize = u16(0)
    let format = package.subdata(in: (package.startIndex + 12)..<(package.startIndex + 16))
    guard format == Data("CmnD".utf8) else { throw ICUDataError.notICUData }
    header = package.subdata(in: package.startIndex..<(package.startIndex + headerSize))
    let table = headerSize
    let count = u32(table)
    var entries: [(name: Int, data: Int)] = []
    for index in 0..<count {
      entries.append((u32(table + 4 + index * 8), u32(table + 8 + index * 8)))
    }
    var items: [Item] = []
    for (index, entry) in entries.enumerated() {
      let nameStart = table + entry.name
      let nameEnd = package[(package.startIndex + nameStart)...].firstIndex(of: 0) ?? package.endIndex
      let name = String(decoding: package[(package.startIndex + nameStart)..<nameEnd], as: UTF8.self)
      let start = table + entry.data
      let end = index + 1 < entries.count ? table + entries[index + 1].data : package.count
      items.append(Item(name: name, bytes: package.subdata(in: (package.startIndex + start)..<(package.startIndex + end))))
    }
    self.items = items
  }

  /// A package with only `kept`, laid out as ICU's own tools do: names
  /// after the table, then each item aligned to 16 bytes.
  func repacked(with kept: [Item]) -> Data {
    var names = Data()
    var nameOffsets: [Int] = []
    let tableSize = 4 + kept.count * 8
    for item in kept {
      nameOffsets.append(tableSize + names.count)
      names.append(Data(item.name.utf8))
      names.append(0)
    }
    var body = Data()
    var dataOffsets: [Int] = []
    var position = tableSize + names.count
    for item in kept {
      let padding = (16 - (header.count + position) % 16) % 16
      body.append(Data(repeating: 0, count: padding))
      position += padding
      dataOffsets.append(position)
      body.append(item.bytes)
      position += item.bytes.count
    }
    var result = header
    func append32(_ value: Int) { result.append(contentsOf: (0..<4).map { UInt8((value >> (8 * $0)) & 0xff) }) }
    append32(kept.count)
    for index in kept.indices {
      append32(nameOffsets[index])
      append32(dataOffsets[index])
    }
    result.append(names)
    result.append(body)
    return result
  }
}

/// Which items English-only data keeps.
enum ICUDataFilter {
  /// A name such as `fr`, `zh_Hant_TW` or `sr_Latn`: a per-locale item.
  static func isLocale(_ base: String) -> Bool {
    base.wholeMatch(of: #/[a-z]{2,3}(_[A-Za-z0-9]+)*/#) != nil
  }

  /// Keeps the root and English locales, and every item that is not
  /// per-locale (supplemental data, normalization, break rules, time
  /// zones…), but drops dictionaries for other scripts, converters and
  /// transliterators, which only other languages use.
  static func keeps(_ name: String) -> Bool {
    let path = name.split(separator: "/").dropFirst().joined(separator: "/")
    let file = path.split(separator: "/").last.map(String.init) ?? path
    let base = file.split(separator: ".").first.map(String.init) ?? file
    let ext = file.split(separator: ".").last.map(String.init) ?? ""
    if path.hasPrefix("translit/") { return base == "root" || base == "en" }
    if ext == "dict" || ext == "cnv" { return false }
    guard ext == "res" else { return true }
    if base == "root" || base == "en" || base.hasPrefix("en_") || base == "res_index" || base == "pool" { return true }
    return !isLocale(base)
  }
}

/// The package as C source: one aligned byte array named as ICU's entry
/// point.
enum CArray {
  static func source(symbol: String, bytes: Data, items: Int, of total: Int) -> String {
    var text = """
      // Generated by hsr-icu-data: ICU's data with the root and English locales
      // only (\(items) of \(total) items, \(bytes.count) bytes). Do not edit.
      #include <stdint.h>

      __attribute__((aligned(16), used)) const uint8_t \(symbol)[\(bytes.count)] = {

      """
    var line = ""
    for (index, byte) in bytes.enumerated() {
      line += "\(byte),"
      if index % 32 == 31 {
        text += line + "\n"
        line = ""
      }
    }
    text += line + "\n};\n"
    return text
  }
}

/// Why the data could not be made.
enum ICUDataError: Error, CustomStringConvertible {
  case usage
  case notOneSegment
  case unsupportedSegment(UInt64)
  case truncated
  case notICUData

  var description: String {
    switch self {
    case .usage: "Usage: hsr-icu-data <data section> <output .c>"
    case .notOneSegment: "The section does not hold exactly one data segment."
    case .unsupportedSegment(let flags): "The data segment has an unsupported form (flags \(flags))."
    case .truncated: "The section ends early."
    case .notICUData: "The segment is not an ICU common data package."
    }
  }
}

do {
  try ICUDataCommand.run(Array(CommandLine.arguments.dropFirst()))
} catch {
  FileHandle.standardError.write(Data("hsr-icu-data: \(error)\n".utf8))
  exit(1)
}
