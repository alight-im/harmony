#include "harmony/kten_log.h"

#include <fcntl.h>
#include <unistd.h>

#include <array>
#include <cerrno>
#include <cstdio>

#include "harmony/paths.h"

namespace harmony {
namespace {

std::array<std::uint32_t, 256> make_crc_table() {
    std::array<std::uint32_t, 256> table{};
    for (std::uint32_t index = 0; index < 256; ++index) {
        std::uint32_t value = index;
        for (int bit = 0; bit < 8; ++bit) {
            value = (value & 1) ? 0xEDB88320u ^ (value >> 1) : value >> 1;
        }
        table[index] = value;
    }
    return table;
}

bool parse_hex32(const std::string &line, std::uint32_t &out) {
    if (line.size() < 9 || line[8] != ' ') {
        return false;
    }
    out = 0;
    for (int index = 0; index < 8; ++index) {
        char c = line[static_cast<std::size_t>(index)];
        int digit = (c >= '0' && c <= '9') ? c - '0' : (c >= 'a' && c <= 'f') ? c - 'a' + 10 : -1;
        if (digit < 0) {
            return false;
        }
        out = (out << 4) | static_cast<std::uint32_t>(digit);
    }
    return true;
}

// Reads the records out of a log's bytes. Answers how many bytes form whole
// lines, so an opener can cut off what follows.
std::size_t parse_log(const std::string &bytes, KtenLogContents &contents) {
    std::size_t start = 0;
    while (start < bytes.size()) {
        std::size_t newline = bytes.find('\n', start);
        if (newline == std::string::npos) {
            contents.truncated_tail = true;
            return start;
        }
        std::string line = bytes.substr(start, newline - start);
        start = newline + 1;
        if (line.empty()) {
            continue;
        }
        std::uint32_t expected = 0;
        std::optional<Kten> record;
        if (parse_hex32(line, expected)) {
            std::string text = line.substr(9);
            if (crc32(text) == expected) {
                record = kten_from_text(text);
            }
        }
        if (record) {
            contents.records.push_back(std::move(*record));
        } else {
            ++contents.skipped;
        }
    }
    return start;
}

bool sync_fd(int fd) {
#ifdef F_FULLFSYNC
    if (::fcntl(fd, F_FULLFSYNC) == 0) {
        return true;
    }
#endif
    return ::fsync(fd) == 0;
}

}  // namespace

std::uint32_t crc32(const std::string &bytes) {
    static const std::array<std::uint32_t, 256> table = make_crc_table();
    std::uint32_t value = 0xFFFFFFFFu;
    for (unsigned char byte : bytes) {
        value = table[(value ^ byte) & 0xFF] ^ (value >> 8);
    }
    return value ^ 0xFFFFFFFFu;
}

std::string kten_log_line(const Kten &record) {
    std::string text = kten_to_text(record);
    char prefix[10];
    std::snprintf(prefix, sizeof(prefix), "%08x ", crc32(text));
    return prefix + text + "\n";
}

KtenLogContents kten_log_read(const std::string &path) {
    KtenLogContents contents;
    if (std::optional<std::string> bytes = read_text_file(path)) {
        parse_log(*bytes, contents);
    }
    return contents;
}

KtenLog::KtenLog(KtenLog &&other) noexcept : fd_(other.fd_), size_(other.size_) {
    other.fd_ = -1;
}

KtenLog &KtenLog::operator=(KtenLog &&other) noexcept {
    if (this != &other) {
        if (fd_ >= 0) {
            ::close(fd_);
        }
        fd_ = other.fd_;
        size_ = other.size_;
        other.fd_ = -1;
    }
    return *this;
}

KtenLog::~KtenLog() {
    if (fd_ >= 0) {
        ::close(fd_);
    }
}

std::optional<KtenLog> KtenLog::open(const std::string &path, KtenLogContents &contents) {
    int fd = ::open(path.c_str(), O_RDWR | O_CREAT | O_CLOEXEC, 0600);
    if (fd < 0) {
        return std::nullopt;
    }
    std::string bytes;
    char buffer[65536];
    while (true) {
        ssize_t count = ::read(fd, buffer, sizeof(buffer));
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            break;
        }
        bytes.append(buffer, static_cast<std::size_t>(count));
    }
    std::size_t whole = parse_log(bytes, contents);
    if (whole != bytes.size()) {
        if (::ftruncate(fd, static_cast<off_t>(whole)) != 0 || !sync_fd(fd)) {
            ::close(fd);
            return std::nullopt;
        }
    }
    KtenLog log;
    log.fd_ = fd;
    log.size_ = whole;
    return log;
}

bool KtenLog::append(const Kten &record) {
    if (fd_ < 0) {
        return false;
    }
    std::string line = kten_log_line(record);
    std::size_t written = 0;
    while (written < line.size()) {
        ssize_t count = ::pwrite(fd_, line.data() + written, line.size() - written,
                                 static_cast<off_t>(size_ + written));
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            ::ftruncate(fd_, static_cast<off_t>(size_));
            return false;
        }
        written += static_cast<std::size_t>(count);
    }
    if (!sync_fd(fd_)) {
        ::ftruncate(fd_, static_cast<off_t>(size_));
        return false;
    }
    size_ += line.size();
    return true;
}

}  // namespace harmony
