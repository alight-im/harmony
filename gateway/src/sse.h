// Server-sent events, read incrementally from a provider's stream.
#ifndef HARMONY_GATEWAY_SSE_H
#define HARMONY_GATEWAY_SSE_H

#include <string>
#include <string_view>

namespace gateway {

class SseReader {
public:
    // Adds bytes and calls `event(name, data)` for each event they complete.
    // Returning false from `event` stops reading; feed answers false too.
    template <typename F>
    bool feed(std::string_view bytes, F &&event) {
        buffer_.append(bytes);
        std::size_t start = 0;
        bool ok = true;
        while (ok) {
            std::size_t end = buffer_.find('\n', start > scanned_ ? start : scanned_);
            if (end == std::string::npos) {
                break;
            }
            std::string_view line(buffer_.data() + start, end - start);
            start = end + 1;
            if (!line.empty() && line.back() == '\r') {
                line.remove_suffix(1);
            }
            if (line.empty()) {
                if (!data_.empty() || !name_.empty()) {
                    ok = event(std::string_view(name_), std::string_view(data_));
                }
                name_.clear();
                data_.clear();
                has_data_ = false;
            } else {
                take(line);
            }
        }
        buffer_.erase(0, start);
        scanned_ = ok ? buffer_.size() : 0;
        return ok;
    }

    // Whatever event the stream ended in the middle of.
    template <typename F>
    void flush(F &&event) {
        if (!buffer_.empty()) {
            std::string_view line(buffer_);
            if (line.back() == '\r') {
                line.remove_suffix(1);
            }
            take(line);
            buffer_.clear();
            scanned_ = 0;
        }
        if (!data_.empty()) {
            event(std::string_view(name_), std::string_view(data_));
        }
        name_.clear();
        data_.clear();
        has_data_ = false;
    }

private:
    void take(std::string_view line) {
        if (line.front() == ':') {
            return;
        }
        std::size_t colon = line.find(':');
        std::string_view field = line.substr(0, colon);
        std::string_view value = colon == std::string_view::npos ? std::string_view() : line.substr(colon + 1);
        if (!value.empty() && value.front() == ' ') {
            value.remove_prefix(1);
        }
        if (field == "data") {
            if (has_data_) {
                data_ += '\n';
            }
            data_.append(value);
            has_data_ = true;
        } else if (field == "event") {
            name_.assign(value);
        }
    }

    std::string buffer_;
    // How much of the buffer is known to hold no line end, so one long line
    // arriving in many pieces is scanned once.
    std::size_t scanned_ = 0;
    std::string name_;
    std::string data_;
    bool has_data_ = false;
};

}  // namespace gateway

#endif
