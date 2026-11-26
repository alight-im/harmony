#include <cctype>
#include <cerrno>
#include <cstdio>
#include <cstdlib>

#include "harmony/kten.h"

namespace harmony {
namespace {

const char hex_digits[] = "0123456789abcdef";

void write_escaped(std::string &out, const std::string &text) {
    out += '"';
    for (char c : text) {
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
            out += c;
        }
    }
    out += '"';
}

std::string float_text(double value) {
    char buffer[40];
    std::snprintf(buffer, sizeof(buffer), "%.17g", value);
    std::string out = buffer;
    if (out.find_first_of(".eEna") == std::string::npos) {
        out += ".0";
    }
    return out;
}

void write_value(std::string &out, const Kten &value) {
    switch (value.kind()) {
    case Kten::Kind::Null:
        out += ".None";
        return;
    case Kten::Kind::Bool:
        out += value.as_bool() ? "true" : "false";
        return;
    case Kten::Kind::Int:
        out += std::to_string(value.as_int());
        return;
    case Kten::Kind::Float:
        out += float_text(value.as_float());
        return;
    case Kten::Kind::Text:
        write_escaped(out, value.as_text());
        return;
    case Kten::Kind::Bytes:
        out += "0x";
        for (std::uint8_t byte : value.as_bytes()) {
            out += hex_digits[byte >> 4];
            out += hex_digits[byte & 15];
        }
        return;
    case Kten::Kind::List:
        out += '[';
        for (std::size_t index = 0; index < value.items().size(); ++index) {
            if (index > 0) {
                out += ", ";
            }
            write_value(out, value.items()[index]);
        }
        out += ']';
        return;
    case Kten::Kind::Object:
        out += value.tag();
        out += " {";
        for (std::size_t index = 0; index < value.fields().size(); ++index) {
            if (index > 0) {
                out += ',';
            }
            out += ' ';
            out += value.fields()[index].name;
            out += ": ";
            write_value(out, value.fields()[index].value);
        }
        out += " }";
        return;
    case Kten::Kind::Case:
        out += '.';
        out += value.tag();
        if (!value.items().empty()) {
            out += '(';
            for (std::size_t index = 0; index < value.items().size(); ++index) {
                if (index > 0) {
                    out += ", ";
                }
                write_value(out, value.items()[index]);
            }
            out += ')';
        }
        return;
    }
}

bool is_ident(char c) {
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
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

struct Parser {
    const std::string &text;
    std::size_t at = 0;
    bool failed = false;
    int depth = 0;

    char peek() {
        return at < text.size() ? text[at] : '\0';
    }

    void skip_space() {
        while (at < text.size() && std::isspace(static_cast<unsigned char>(text[at]))) {
            ++at;
        }
    }

    bool eat(char c) {
        skip_space();
        if (peek() == c) {
            ++at;
            return true;
        }
        return false;
    }

    std::string ident() {
        std::size_t start = at;
        while (at < text.size() && is_ident(text[at])) {
            ++at;
        }
        return text.substr(start, at - start);
    }

    std::string string() {
        ++at;
        std::string out;
        while (at < text.size()) {
            char c = text[at++];
            if (c == '"') {
                return out;
            }
            if (c != '\\') {
                out += c;
                continue;
            }
            char escaped = peek();
            ++at;
            switch (escaped) {
            case 'n':
                out += '\n';
                break;
            case 'r':
                out += '\r';
                break;
            case 't':
                out += '\t';
                break;
            case '"':
            case '\\':
                out += escaped;
                break;
            default:
                failed = true;
                return out;
            }
        }
        failed = true;
        return out;
    }

    Kten number() {
        std::size_t start = at;
        if (peek() == '-') {
            ++at;
        }
        if (text.compare(at, 2, "0x") == 0) {
            at += 2;
            std::vector<std::uint8_t> raw;
            while (hex_value(peek()) >= 0) {
                int high = hex_value(text[at++]);
                int low = hex_value(peek());
                if (low < 0) {
                    failed = true;
                    return Kten();
                }
                ++at;
                raw.push_back(static_cast<std::uint8_t>(high * 16 + low));
            }
            return Kten::bytes(std::move(raw));
        }
        bool real = false;
        while (at < text.size()) {
            char c = text[at];
            if (c == '.' || c == 'e' || c == 'E' || ((c == '+' || c == '-') && real)) {
                real = true;
            } else if (!std::isdigit(static_cast<unsigned char>(c))) {
                break;
            }
            ++at;
        }
        std::string digits = text.substr(start, at - start);
        char *end = nullptr;
        if (real) {
            double value = std::strtod(digits.c_str(), &end);
            failed = failed || end == digits.c_str() || *end != '\0';
            return Kten::floating(value);
        }
        errno = 0;
        long long value = std::strtoll(digits.c_str(), &end, 10);
        failed = failed || end == digits.c_str() || *end != '\0' || errno != 0;
        return Kten::integer(value);
    }

    Kten fields(Kten object) {
        while (!failed) {
            if (eat('}')) {
                return object;
            }
            skip_space();
            std::string name = ident();
            if (name.empty() || !eat(':')) {
                failed = true;
                break;
            }
            object.set(std::move(name), value());
            if (!eat(',')) {
                failed = failed || !eat('}');
                return object;
            }
        }
        return object;
    }

    Kten value() {
        if (++depth > 256) {
            failed = true;
            return Kten();
        }
        Kten out = read_value();
        --depth;
        return out;
    }

    Kten read_value() {
        skip_space();
        char c = peek();
        if (c == '"') {
            return Kten::text(string());
        }
        if (c == '[') {
            ++at;
            Kten out = Kten::list();
            if (eat(']')) {
                return out;
            }
            while (!failed) {
                out.push(value());
                if (!eat(',')) {
                    failed = failed || !eat(']');
                    return out;
                }
                if (eat(']')) {
                    return out;
                }
            }
            return out;
        }
        if (c == '{') {
            ++at;
            return fields(Kten::object(""));
        }
        if (c == '.') {
            ++at;
            std::string name = ident();
            if (name.empty()) {
                failed = true;
                return Kten();
            }
            std::vector<Kten> payload;
            if (eat('(')) {
                while (!failed && !eat(')')) {
                    payload.push_back(value());
                    if (!eat(',')) {
                        failed = failed || !eat(')');
                        break;
                    }
                }
            }
            if (name == "None" && payload.empty()) {
                return Kten();
            }
            return Kten::variant(std::move(name), std::move(payload));
        }
        if (c == '-' || std::isdigit(static_cast<unsigned char>(c))) {
            return number();
        }
        std::string name = ident();
        if (name == "true" || name == "false") {
            return Kten::boolean(name == "true");
        }
        if (name.empty() || !eat('{')) {
            failed = true;
            return Kten();
        }
        return fields(Kten::object(std::move(name)));
    }
};

}  // namespace

std::string kten_to_text(const Kten &value) {
    std::string out;
    write_value(out, value);
    return out;
}

std::optional<Kten> kten_from_text(const std::string &text) {
    Parser parser{text};
    Kten value = parser.value();
    parser.skip_space();
    if (parser.failed || parser.at != text.size()) {
        return std::nullopt;
    }
    return value;
}

}  // namespace harmony
