#include "json.h"

namespace gateway {

void append_string(std::string &out, std::string_view text) {
    static const char hex[] = "0123456789abcdef";
    out.reserve(out.size() + text.size() + 2);
    out += '"';
    std::size_t start = 0;
    for (std::size_t index = 0; index < text.size(); ++index) {
        unsigned char c = static_cast<unsigned char>(text[index]);
        if (c >= 0x20 && c != '"' && c != '\\') {
            continue;
        }
        out.append(text.data() + start, index - start);
        start = index + 1;
        switch (c) {
        case '"':
            out += "\\\"";
            break;
        case '\\':
            out += "\\\\";
            break;
        case '\n':
            out += "\\n";
            break;
        case '\r':
            out += "\\r";
            break;
        case '\t':
            out += "\\t";
            break;
        default:
            out += "\\u00";
            out += hex[c >> 4];
            out += hex[c & 0xf];
        }
    }
    out.append(text.data() + start, text.size() - start);
    out += '"';
}

bool member(Element object, std::string_view key, Element &out) {
    if (!object.is_object()) {
        return false;
    }
    return object.at_key(key).get(out) == simdjson::SUCCESS;
}

std::string_view text(Element object, std::string_view key, std::string_view fallback) {
    Element value;
    std::string_view out;
    if (member(object, key, value) && value.get(out) == simdjson::SUCCESS) {
        return out;
    }
    return fallback;
}

std::int64_t integer(Element object, std::string_view key, std::int64_t fallback) {
    Element value;
    if (!member(object, key, value)) {
        return fallback;
    }
    std::int64_t out;
    if (value.get(out) == simdjson::SUCCESS) {
        return out;
    }
    double real;
    if (value.get(real) == simdjson::SUCCESS) {
        return static_cast<std::int64_t>(real);
    }
    return fallback;
}

double number(Element object, std::string_view key, double fallback) {
    Element value;
    double out;
    if (member(object, key, value) && value.get(out) == simdjson::SUCCESS) {
        return out;
    }
    return fallback;
}

bool boolean(Element object, std::string_view key, bool fallback) {
    Element value;
    bool out;
    if (member(object, key, value) && value.get(out) == simdjson::SUCCESS) {
        return out;
    }
    return fallback;
}

bool is_string(Element element) {
    return element.type() == simdjson::dom::element_type::STRING;
}

std::string raw(Element element) {
    return simdjson::minify(element);
}

bool valid_object(simdjson::dom::parser &parser, std::string_view text) {
    Element parsed;
    if (parser.parse(text.data(), text.size()).get(parsed) != simdjson::SUCCESS) {
        return false;
    }
    return parsed.is_object();
}

}  // namespace gateway
