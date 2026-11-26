#ifndef HARMONY_KTEN_H
#define HARMONY_KTEN_H

// Kten -- Kira Transport Encoding, in C++.
//
// One value model with two encodings: a textual form that is a Kira value
// literal, and a compact binary form. Both match `foundation/app/Kten.kira`
// byte for byte, so a value written here reads back in Kira and the reverse.
//
// Reading never traps. Malformed bytes or text answer `std::nullopt`; a missing
// field or a value of the wrong type answers the fallback the caller passes.

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

namespace harmony {

struct KtenField;

class Kten {
public:
    enum class Kind : std::uint8_t { Null, Bool, Int, Float, Text, Bytes, List, Object, Case };

    Kten() = default;

    static Kten null();
    static Kten boolean(bool value);
    static Kten integer(std::int64_t value);
    static Kten floating(double value);
    static Kten text(std::string value);
    static Kten bytes(std::vector<std::uint8_t> value);
    static Kten list();
    static Kten list(std::vector<Kten> items);
    // A tagged object `Tag { ... }`, or a bare `{ ... }` when `tag` is empty.
    static Kten object(std::string tag);
    static Kten variant(std::string name);
    static Kten variant(std::string name, std::vector<Kten> payload);

    Kind kind() const { return kind_; }
    bool is(Kind kind) const { return kind_ == kind; }

    // The object's type tag, or the case's name. Empty otherwise.
    const std::string &tag() const { return tag_; }

    // Object building: appends a field. Returns *this so fields chain.
    Kten &set(std::string name, Kten value);
    Kten &set(std::string name, std::string value);
    Kten &set(std::string name, const char *value);
    Kten &set(std::string name, std::int64_t value);
    Kten &set(std::string name, int value);
    Kten &set(std::string name, bool value);

    // List building.
    Kten &push(Kten value);

    // The field named `name`, or null when absent or not an object.
    const Kten *get(const std::string &name) const;

    std::string text_or(const std::string &name, const std::string &fallback = "") const;
    std::int64_t int_or(const std::string &name, std::int64_t fallback = 0) const;
    bool bool_or(const std::string &name, bool fallback = false) const;

    bool as_bool() const { return flag_; }
    std::int64_t as_int() const { return number_; }
    double as_float() const { return real_; }
    const std::string &as_text() const { return string_; }
    const std::vector<std::uint8_t> &as_bytes() const { return raw_; }
    // List items, or a case's payload.
    const std::vector<Kten> &items() const { return items_; }
    const std::vector<KtenField> &fields() const { return fields_; }

private:
    Kind kind_ = Kind::Null;
    bool flag_ = false;
    std::int64_t number_ = 0;
    double real_ = 0.0;
    std::string string_;
    std::string tag_;
    std::vector<std::uint8_t> raw_;
    std::vector<Kten> items_;
    std::vector<KtenField> fields_;
};

struct KtenField {
    std::string name;
    Kten value;
};

// Defined once KtenField is complete: from C++20 a vector of it needs the
// full type wherever a Kten is created or destroyed.
inline Kten Kten::null() { return Kten(); }
inline Kten Kten::list() { return list(std::vector<Kten>()); }
inline Kten Kten::variant(std::string name) { return variant(std::move(name), std::vector<Kten>()); }
inline Kten &Kten::set(std::string name, std::string value) { return set(std::move(name), text(std::move(value))); }
inline Kten &Kten::set(std::string name, const char *value) { return set(std::move(name), text(value)); }
inline Kten &Kten::set(std::string name, std::int64_t value) { return set(std::move(name), integer(value)); }
inline Kten &Kten::set(std::string name, int value) { return set(std::move(name), integer(value)); }
inline Kten &Kten::set(std::string name, bool value) { return set(std::move(name), boolean(value)); }

// Binary form, for transport.
std::vector<std::uint8_t> kten_encode(const Kten &value);
std::optional<Kten> kten_decode(const std::vector<std::uint8_t> &bytes);

// Textual form: a Kira value literal on one line. Newlines inside strings are
// escaped, so a written value never contains a raw newline.
std::string kten_to_text(const Kten &value);
std::optional<Kten> kten_from_text(const std::string &text);

}  // namespace harmony

#endif
