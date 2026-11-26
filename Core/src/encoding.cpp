#include "harmony/encoding.h"

#include <random>

namespace harmony {
namespace {

std::uint32_t rotate_left(std::uint32_t value, int bits) {
    return (value << bits) | (value >> (32 - bits));
}

const char base64_alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

int base64_value(char c) {
    if (c >= 'A' && c <= 'Z') {
        return c - 'A';
    }
    if (c >= 'a' && c <= 'z') {
        return c - 'a' + 26;
    }
    if (c >= '0' && c <= '9') {
        return c - '0' + 52;
    }
    if (c == '+' || c == '-') {
        return 62;
    }
    if (c == '/' || c == '_') {
        return 63;
    }
    return -1;
}

int hex_value(char c) {
    if (c >= '0' && c <= '9') {
        return c - '0';
    }
    if (c >= 'a' && c <= 'f') {
        return c - 'a' + 10;
    }
    if (c >= 'A' && c <= 'F') {
        return c - 'A' + 10;
    }
    return -1;
}

}  // namespace

std::array<std::uint8_t, 20> sha1(const std::string &bytes) {
    std::uint32_t h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    std::string message = bytes;
    std::uint64_t bit_length = static_cast<std::uint64_t>(bytes.size()) * 8;
    message += static_cast<char>(0x80);
    while (message.size() % 64 != 56) {
        message += '\0';
    }
    for (int shift = 56; shift >= 0; shift -= 8) {
        message += static_cast<char>((bit_length >> shift) & 0xFF);
    }
    for (std::size_t chunk = 0; chunk < message.size(); chunk += 64) {
        std::uint32_t w[80];
        for (int i = 0; i < 16; ++i) {
            w[i] = 0;
            for (int b = 0; b < 4; ++b) {
                w[i] = (w[i] << 8) | static_cast<std::uint8_t>(message[chunk + static_cast<std::size_t>(i * 4 + b)]);
            }
        }
        for (int i = 16; i < 80; ++i) {
            w[i] = rotate_left(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        }
        std::uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4];
        for (int i = 0; i < 80; ++i) {
            std::uint32_t f, k;
            if (i < 20) {
                f = (b & c) | (~b & d);
                k = 0x5A827999;
            } else if (i < 40) {
                f = b ^ c ^ d;
                k = 0x6ED9EBA1;
            } else if (i < 60) {
                f = (b & c) | (b & d) | (c & d);
                k = 0x8F1BBCDC;
            } else {
                f = b ^ c ^ d;
                k = 0xCA62C1D6;
            }
            std::uint32_t next = rotate_left(a, 5) + f + e + k + w[i];
            e = d;
            d = c;
            c = rotate_left(b, 30);
            b = a;
            a = next;
        }
        h[0] += a;
        h[1] += b;
        h[2] += c;
        h[3] += d;
        h[4] += e;
    }
    std::array<std::uint8_t, 20> digest{};
    for (int i = 0; i < 5; ++i) {
        for (int b = 0; b < 4; ++b) {
            digest[static_cast<std::size_t>(i * 4 + b)] = static_cast<std::uint8_t>(h[i] >> (24 - b * 8));
        }
    }
    return digest;
}

std::string base64_encode(const std::string &bytes) {
    std::string out;
    out.reserve((bytes.size() + 2) / 3 * 4);
    std::size_t index = 0;
    while (index + 2 < bytes.size()) {
        std::uint32_t triple = (static_cast<std::uint8_t>(bytes[index]) << 16) |
                               (static_cast<std::uint8_t>(bytes[index + 1]) << 8) |
                               static_cast<std::uint8_t>(bytes[index + 2]);
        out += base64_alphabet[(triple >> 18) & 63];
        out += base64_alphabet[(triple >> 12) & 63];
        out += base64_alphabet[(triple >> 6) & 63];
        out += base64_alphabet[triple & 63];
        index += 3;
    }
    std::size_t rest = bytes.size() - index;
    if (rest > 0) {
        std::uint32_t triple = static_cast<std::uint8_t>(bytes[index]) << 16;
        if (rest == 2) {
            triple |= static_cast<std::uint8_t>(bytes[index + 1]) << 8;
        }
        out += base64_alphabet[(triple >> 18) & 63];
        out += base64_alphabet[(triple >> 12) & 63];
        out += rest == 2 ? base64_alphabet[(triple >> 6) & 63] : '=';
        out += '=';
    }
    return out;
}

std::optional<std::string> base64_decode(const std::string &text) {
    std::string out;
    std::uint32_t buffer = 0;
    int bits = 0;
    for (char c : text) {
        if (c == '=' || c == '\n' || c == '\r' || c == ' ') {
            continue;
        }
        int value = base64_value(c);
        if (value < 0) {
            return std::nullopt;
        }
        buffer = (buffer << 6) | static_cast<std::uint32_t>(value);
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out += static_cast<char>((buffer >> bits) & 0xFF);
        }
    }
    return out;
}

std::string url_decode(const std::string &text) {
    std::string out;
    for (std::size_t index = 0; index < text.size(); ++index) {
        char c = text[index];
        if (c == '+') {
            out += ' ';
        } else if (c == '%' && index + 2 < text.size() && hex_value(text[index + 1]) >= 0 &&
                   hex_value(text[index + 2]) >= 0) {
            out += static_cast<char>(hex_value(text[index + 1]) * 16 + hex_value(text[index + 2]));
            index += 2;
        } else {
            out += c;
        }
    }
    return out;
}

std::string hex_encode(const std::string &bytes) {
    static const char digits[] = "0123456789abcdef";
    std::string out;
    out.reserve(bytes.size() * 2);
    for (unsigned char byte : bytes) {
        out += digits[byte >> 4];
        out += digits[byte & 0x0F];
    }
    return out;
}

std::string hmac_sha1_hex(const std::string &key, const std::string &message) {
    std::string block = key;
    if (block.size() > 64) {
        std::array<std::uint8_t, 20> digest = sha1(block);
        block.assign(digest.begin(), digest.end());
    }
    block.resize(64, '\0');
    std::string inner(64, '\0');
    std::string outer(64, '\0');
    for (std::size_t index = 0; index < 64; ++index) {
        inner[index] = static_cast<char>(block[index] ^ 0x36);
        outer[index] = static_cast<char>(block[index] ^ 0x5c);
    }
    std::array<std::uint8_t, 20> first = sha1(inner + message);
    std::array<std::uint8_t, 20> second = sha1(outer + std::string(first.begin(), first.end()));
    return hex_encode(std::string(second.begin(), second.end()));
}

std::string random_hex(std::size_t count) {
    std::random_device source;
    std::string bytes;
    for (std::size_t index = 0; index < count; ++index) {
        bytes += static_cast<char>(source() & 0xFF);
    }
    return hex_encode(bytes);
}

}  // namespace harmony
