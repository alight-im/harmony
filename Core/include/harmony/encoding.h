#ifndef HARMONY_ENCODING_H
#define HARMONY_ENCODING_H

// Byte encodings the server needs: SHA-1 for the WebSocket handshake and
// tunnel keys, base64, hex, and URL percent-decoding.

#include <array>
#include <cstdint>
#include <optional>
#include <string>

namespace harmony {

std::array<std::uint8_t, 20> sha1(const std::string &bytes);
std::string base64_encode(const std::string &bytes);
std::optional<std::string> base64_decode(const std::string &text);
std::string url_decode(const std::string &text);
std::string hex_encode(const std::string &bytes);
std::string hmac_sha1_hex(const std::string &key, const std::string &message);
// `count` bytes from the system's random source, as hex.
std::string random_hex(std::size_t count);

}  // namespace harmony

#endif
