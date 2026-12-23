#include "base/json.hpp"

#include <charconv>
#include <sstream>

#include "base/error.hpp"

namespace iso {

namespace {

// Reads the number at the start of a text. Returns its length, or 0 if there is none.
size_t readNumber(std::string_view text, double& number) {
#ifdef __cpp_lib_to_chars
  const auto [end, error] = std::from_chars(text.data(), text.data() + text.size(), number);
  return error == std::errc() ? size_t(end - text.data()) : 0;
#else  // libc++ cannot do this on macOS before version 26
  const std::string digits(text.substr(0, text.find_first_not_of("+-.0123456789eE")));
  std::istringstream in(digits);
  in.imbue(std::locale::classic());
  return in >> number && in.eof() ? digits.size() : 0;
#endif
}

}  // namespace

struct Json::Reader {
  std::string_view text;
  size_t at = 0;

  [[noreturn]] void stop() const { fail(ISO_ERROR_ARGUMENT, "The file is damaged at letter {} of its JSON", at); }
  char next() {
    while (at < text.size() && std::string_view(" \t\r\n").contains(text[at])) at++;
    return at < text.size() ? text[at] : '\0';
  }
  void take(char expected) {
    if (next() != expected) stop();
    at++;
  }
  bool skip(char wanted) {
    if (next() != wanted) return false;
    at++;
    return true;
  }

  std::string string() {
    take('"');
    std::string out;
    while (at < text.size() && text[at] != '"') {
      char letter = text[at++];
      if (letter == '\\') {
        if (at == text.size()) stop();
        letter = text[at++];
        if (letter == 'n') letter = '\n';
        if (letter == 't') letter = '\t';
        if (letter == 'u') {  // names in models are plain, so the number is only skipped
          at += 4;
          letter = '?';
        }
      }
      out += letter;
    }
    take('"');
    return out;
  }

  Json value() {
    Json json;
    const char first = next();
    if (first == '{') {
      json.kind_ = Kind::object;
      at++;
      if (skip('}')) return json;
      do {
        std::string name = string();
        take(':');
        json.members_.insert_or_assign(std::move(name), value());
      } while (skip(','));
      take('}');
    } else if (first == '[') {
      json.kind_ = Kind::list;
      at++;
      if (skip(']')) return json;
      do json.list_.push_back(value());
      while (skip(','));
      take(']');
    } else if (first == '"') {
      json.kind_ = Kind::text;
      json.text_ = string();
    } else if (first == 't' || first == 'f' || first == 'n') {
      json.kind_ = first == 'n' ? Kind::null : Kind::truth;
      json.number_ = first == 't';
      at += first == 'f' ? 5 : 4;
    } else {
      json.kind_ = Kind::number;
      const size_t length = readNumber(text.substr(at), json.number_);
      if (!length) stop();
      at += length;
    }
    return json;
  }
};

Json Json::parse(std::string_view text) {
  Reader reader{text};
  return reader.value();
}

const Json& Json::operator[](std::string_view name) const {
  static const Json nothing;
  const auto found = members_.find(name);
  return found == members_.end() ? nothing : found->second;
}

const Json& Json::operator[](size_t i) const {
  static const Json nothing;
  return i < list_.size() ? list_[i] : nothing;
}

}  // namespace iso
