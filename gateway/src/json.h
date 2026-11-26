// JSON in the gateway: simdjson reads, and a string builder writes. Nothing
// here allocates a tree to produce output.
#ifndef HARMONY_GATEWAY_JSON_H
#define HARMONY_GATEWAY_JSON_H

#include <simdjson.h>

#include <cstdint>
#include <string>
#include <string_view>

namespace gateway {

using Element = simdjson::dom::element;

// Appends `text` as a quoted JSON string.
void append_string(std::string &out, std::string_view text);

// Appends `"key":` with the key quoted.
inline void append_key(std::string &out, std::string_view key) {
    append_string(out, key);
    out += ':';
}

// A member of an object, or an empty result when absent or of another type.
std::string_view text(Element object, std::string_view key, std::string_view fallback = {});
std::int64_t integer(Element object, std::string_view key, std::int64_t fallback = 0);
double number(Element object, std::string_view key, double fallback = 0);
bool boolean(Element object, std::string_view key, bool fallback = false);
bool member(Element object, std::string_view key, Element &out);
bool is_string(Element element);

// An element written back as compact JSON.
std::string raw(Element element);

// Whether `text` parses as a JSON object.
bool valid_object(simdjson::dom::parser &parser, std::string_view text);

}  // namespace gateway

#endif
