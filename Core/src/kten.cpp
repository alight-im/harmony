#include "harmony/kten.h"

#include <cstdlib>

namespace harmony {

Kten Kten::boolean(bool value) {
    Kten out;
    out.kind_ = Kind::Bool;
    out.flag_ = value;
    return out;
}

Kten Kten::integer(std::int64_t value) {
    Kten out;
    out.kind_ = Kind::Int;
    out.number_ = value;
    return out;
}

Kten Kten::floating(double value) {
    Kten out;
    out.kind_ = Kind::Float;
    out.real_ = value;
    return out;
}

Kten Kten::text(std::string value) {
    Kten out;
    out.kind_ = Kind::Text;
    out.string_ = std::move(value);
    return out;
}

Kten Kten::bytes(std::vector<std::uint8_t> value) {
    Kten out;
    out.kind_ = Kind::Bytes;
    out.raw_ = std::move(value);
    return out;
}

Kten Kten::list(std::vector<Kten> items) {
    Kten out;
    out.kind_ = Kind::List;
    out.items_ = std::move(items);
    return out;
}

Kten Kten::object(std::string tag) {
    Kten out;
    out.kind_ = Kind::Object;
    out.tag_ = std::move(tag);
    return out;
}

Kten Kten::variant(std::string name, std::vector<Kten> payload) {
    Kten out;
    out.kind_ = Kind::Case;
    out.tag_ = std::move(name);
    out.items_ = std::move(payload);
    return out;
}

Kten &Kten::set(std::string name, Kten value) {
    fields_.push_back(KtenField{std::move(name), std::move(value)});
    return *this;
}

Kten &Kten::push(Kten value) {
    items_.push_back(std::move(value));
    return *this;
}

const Kten *Kten::get(const std::string &name) const {
    if (kind_ != Kind::Object) {
        return nullptr;
    }
    for (const KtenField &field : fields_) {
        if (field.name == name) {
            return &field.value;
        }
    }
    return nullptr;
}

std::string Kten::text_or(const std::string &name, const std::string &fallback) const {
    const Kten *value = get(name);
    return value && value->is(Kind::Text) ? value->as_text() : fallback;
}

std::int64_t Kten::int_or(const std::string &name, std::int64_t fallback) const {
    const Kten *value = get(name);
    return value && value->is(Kind::Int) ? value->as_int() : fallback;
}

bool Kten::bool_or(const std::string &name, bool fallback) const {
    const Kten *value = get(name);
    return value && value->is(Kind::Bool) ? value->as_bool() : fallback;
}

// --- Binary ------------------------------------------------------------------

namespace {

void put_var_uint(std::vector<std::uint8_t> &out, std::uint64_t value) {
    while (value >= 128) {
        out.push_back(static_cast<std::uint8_t>((value & 127) | 128));
        value >>= 7;
    }
    out.push_back(static_cast<std::uint8_t>(value));
}

void put_var_int(std::vector<std::uint8_t> &out, std::int64_t value) {
    if (value >= 0) {
        put_var_uint(out, static_cast<std::uint64_t>(value) * 2);
    } else {
        put_var_uint(out, static_cast<std::uint64_t>(-(value + 1)) * 2 + 1);
    }
}

void put_string(std::vector<std::uint8_t> &out, const std::string &value) {
    put_var_uint(out, value.size());
    out.insert(out.end(), value.begin(), value.end());
}

void put_value(std::vector<std::uint8_t> &out, const Kten &value) {
    out.push_back(static_cast<std::uint8_t>(value.kind()));
    switch (value.kind()) {
    case Kten::Kind::Null:
        break;
    case Kten::Kind::Bool:
        out.push_back(value.as_bool() ? 1 : 0);
        break;
    case Kten::Kind::Int:
        put_var_int(out, value.as_int());
        break;
    case Kten::Kind::Float:
        // Carried as decimal text, as Kten.kira does until it has float bits.
        put_string(out, kten_to_text(value));
        break;
    case Kten::Kind::Text:
        put_string(out, value.as_text());
        break;
    case Kten::Kind::Bytes:
        put_var_uint(out, value.as_bytes().size());
        out.insert(out.end(), value.as_bytes().begin(), value.as_bytes().end());
        break;
    case Kten::Kind::List:
        put_var_uint(out, value.items().size());
        for (const Kten &item : value.items()) {
            put_value(out, item);
        }
        break;
    case Kten::Kind::Object:
        put_string(out, value.tag());
        put_var_uint(out, value.fields().size());
        for (const KtenField &field : value.fields()) {
            put_string(out, field.name);
            put_value(out, field.value);
        }
        break;
    case Kten::Kind::Case:
        put_string(out, value.tag());
        put_var_uint(out, value.items().size());
        for (const Kten &item : value.items()) {
            put_value(out, item);
        }
        break;
    }
}

// A cursor that never reads past the end: on any overrun it marks itself
// failed and every later read answers a default.
struct KtenReader {
    const std::vector<std::uint8_t> &bytes;
    std::size_t cursor = 0;
    bool failed = false;
    int depth = 0;

    std::uint8_t byte() {
        if (failed || cursor >= bytes.size()) {
            failed = true;
            return 0;
        }
        return bytes[cursor++];
    }

    std::uint64_t var_uint() {
        std::uint64_t result = 0;
        for (int shift = 0; shift <= 63; shift += 7) {
            std::uint8_t next = byte();
            if (failed) {
                return 0;
            }
            result |= static_cast<std::uint64_t>(next & 127) << shift;
            if ((next & 128) == 0) {
                return result;
            }
        }
        failed = true;
        return 0;
    }

    std::int64_t var_int() {
        std::uint64_t raw = var_uint();
        std::int64_t half = static_cast<std::int64_t>(raw >> 1);
        return (raw & 1) == 0 ? half : -half - 1;
    }

    std::size_t length() {
        std::uint64_t count = var_uint();
        if (failed || count > bytes.size() - cursor) {
            failed = true;
            return 0;
        }
        return static_cast<std::size_t>(count);
    }

    std::string string() {
        std::size_t count = length();
        std::string out(bytes.begin() + static_cast<std::ptrdiff_t>(cursor),
                        bytes.begin() + static_cast<std::ptrdiff_t>(cursor + count));
        cursor += count;
        return out;
    }

    Kten value() {
        if (++depth > 256) {
            failed = true;
        }
        Kten out = read_value();
        --depth;
        return out;
    }

    Kten read_value() {
        std::uint8_t tag = byte();
        if (failed) {
            return Kten();
        }
        switch (static_cast<Kten::Kind>(tag)) {
        case Kten::Kind::Null:
            return Kten();
        case Kten::Kind::Bool:
            return Kten::boolean(byte() != 0);
        case Kten::Kind::Int:
            return Kten::integer(var_int());
        case Kten::Kind::Float:
            return Kten::floating(std::strtod(string().c_str(), nullptr));
        case Kten::Kind::Text:
            return Kten::text(string());
        case Kten::Kind::Bytes: {
            std::size_t count = length();
            std::vector<std::uint8_t> raw(bytes.begin() + static_cast<std::ptrdiff_t>(cursor),
                                          bytes.begin() + static_cast<std::ptrdiff_t>(cursor + count));
            cursor += count;
            return Kten::bytes(std::move(raw));
        }
        case Kten::Kind::List: {
            std::size_t count = length();
            Kten out = Kten::list();
            for (std::size_t index = 0; index < count && !failed; ++index) {
                out.push(value());
            }
            return out;
        }
        case Kten::Kind::Object: {
            Kten out = Kten::object(string());
            std::size_t count = length();
            for (std::size_t index = 0; index < count && !failed; ++index) {
                std::string name = string();
                out.set(std::move(name), value());
            }
            return out;
        }
        case Kten::Kind::Case: {
            std::string name = string();
            std::size_t count = length();
            std::vector<Kten> payload;
            for (std::size_t index = 0; index < count && !failed; ++index) {
                payload.push_back(value());
            }
            return Kten::variant(std::move(name), std::move(payload));
        }
        }
        failed = true;
        return Kten();
    }
};

}  // namespace

std::vector<std::uint8_t> kten_encode(const Kten &value) {
    std::vector<std::uint8_t> out;
    put_value(out, value);
    return out;
}

std::optional<Kten> kten_decode(const std::vector<std::uint8_t> &bytes) {
    KtenReader reader{bytes};
    Kten value = reader.value();
    if (reader.failed) {
        return std::nullopt;
    }
    return value;
}

}  // namespace harmony
