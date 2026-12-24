#pragma once
#include <cstdint>
#include <ctime>
#include <functional>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <vector>
#include "json.hpp"
using json = nlohmann::json;
using std::string; using std::vector; using std::function;

int64_t nowMs();
string uuid();
string readFile(const string& path);
/// Whole or not at all: another name first, and then in its place.
bool writeFile(const string& path, const string& data);
bool exists(const string& path);
void makeDirs(const string& path);
int64_t fileSize(const string& path);
string trim(const string& s);
vector<string> split(const string& s, char c);
string join(const vector<string>& v, const string& with);
/// Lower case and without accents, to compare what people type.
string fold(const string& s);
vector<uint32_t> runes(const string& s);
string utf8(uint32_t c);
string cut(const string& s, size_t runes);
string urlEncode(const string& s);
/// What an html summary says, without its tags.
string plain(const string& html);

// ---- Values that may be missing, or be something else
string str(const json& j, const char* key, const string& def = "");
double num(const json& j, const char* key, double def = 0);
bool yes(const json& j, const char* key);
json parse(const string& s);
/// What is under a name, or the other when it is missing or is not of its kind: what comes from outside is never trusted.
inline json of(const json& j, const string& k, const json& d) { if (!j.is_object()) return d; auto i = j.find(k); return i != j.end() && (i->type() == d.type() || (i->is_number() && d.is_number()) || (d.is_null() && !i->is_discarded())) ? *i : d; }
inline bool of(const json& j, const string& k, bool d) { if (!j.is_object()) return d; auto i = j.find(k); return i != j.end() && i->is_boolean() ? i->get<bool>() : d; }
inline double of(const json& j, const string& k, double d) { return num(j, k.c_str(), d); }
inline int of(const json& j, const string& k, int d) { return int(num(j, k.c_str(), d)); }
inline string of(const json& j, const string& k, const char* d) { return str(j, k.c_str(), d); }
inline string firstAuthor(const json& b) { json a = of(b, "authors", json::array()); return !a.empty() && a[0].is_string() ? a[0].get<string>() : ""; }

// ---- Languages. Spanish is the key of everything.
void setLanguage(const string& code);
const string& language();
/// "{}" are filled in with what follows.
string tr(const string& key);
string trKnown(const string& k);
string tr(const string& key, const vector<string>& with);

// ---- Ways of saying things
string percent(double p);
/// With one decimal, as each language writes it; `share` is that of a hundred.
string decimal(double v); string share(double p);
string duration(double seconds);
string sizeText(double bytes);
string dayOf(int64_t ms);
string today();
string addDays(const string& day, int n);
/// "hoy", "ayer" or the day.
string lately(double ms);
string monthName(int m, bool whole);
int tzMinutes();
/// "12 de enero", as each language says it.
string niceDay(const string& day);
/// Whole days from one to the other.
int daysBetween(const string& a, const string& b);
/// Whether a folder of the library says what its books are about, and not when they came.
bool isGenre(const string& name);

// ---- Work away from the screen. What it brings is seen to on the main thread.
void later(function<function<void()>()> work);
template <class T> void later(function<T()> work, function<void(T)> then) {
    later([=]() -> function<void()> { auto r = std::make_shared<T>(work()); return [=] { then(std::move(*r)); }; });
}
/// Runs what has come back. True when there was something.
bool attend();
bool busy();
void onMain(function<void()> f);
/// What has to live until the work it asked for is back: the page on screen.
extern function<std::shared_ptr<void>()> keeper;
#ifndef APP_VERSION
#define APP_VERSION "1.6"
#endif

struct Asset { const unsigned char* data; size_t size; };
Asset asset(const string& name);
