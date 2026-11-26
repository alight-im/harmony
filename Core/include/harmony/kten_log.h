#ifndef HARMONY_KTEN_LOG_H
#define HARMONY_KTEN_LOG_H

// An append-only file of Kten records, the storage every `.kten` file uses.
//
// One record per line: eight hex digits of CRC-32 over the record's text, a
// space, the record in Kten's textual form, and a newline. The file is only
// ever appended to and never rewritten in place, so a crash can cost at most
// the record being written. That torn record is cut off when the log is next
// opened; a line whose checksum does not match is skipped and reported, never
// allowed to take the rest of the file with it.
//
// The format is plain text on purpose: `cat` reads a conversation.

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include "harmony/kten.h"

namespace harmony {

struct KtenLogContents {
    std::vector<Kten> records;
    // Lines that were complete but failed their checksum or did not parse.
    int skipped = 0;
    // Whether an unfinished last line was cut off.
    bool truncated_tail = false;
};

class KtenLog {
public:
    KtenLog() = default;
    KtenLog(const KtenLog &) = delete;
    KtenLog &operator=(const KtenLog &) = delete;
    KtenLog(KtenLog &&other) noexcept;
    KtenLog &operator=(KtenLog &&other) noexcept;
    ~KtenLog();

    // Opens the log at `path`, creating it when absent, and reads every intact
    // record into `contents`. Answers nullopt when the file cannot be opened.
    static std::optional<KtenLog> open(const std::string &path, KtenLogContents &contents);

    // Appends one record and flushes it to disk before answering. A failed or
    // short write is rolled back so the file never ends in half a record.
    bool append(const Kten &record);

    bool valid() const { return fd_ >= 0; }

private:
    int fd_ = -1;
    std::uint64_t size_ = 0;
};

// Reads every intact record of a log without opening it for writing.
KtenLogContents kten_log_read(const std::string &path);

// One record as the line the log stores, newline included.
std::string kten_log_line(const Kten &record);

std::uint32_t crc32(const std::string &bytes);

}  // namespace harmony

#endif
