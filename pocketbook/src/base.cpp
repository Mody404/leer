#include <cstring>
#include "base.h"
#include <condition_variable>
#include <deque>
#include <dirent.h>
#include <fcntl.h>
#include <mutex>
#include <random>
#include <sys/stat.h>
#include <sys/time.h>
#include <thread>
#include <unistd.h>

int64_t nowMs() { timeval t; gettimeofday(&t, nullptr); return int64_t(t.tv_sec) * 1000 + t.tv_usec / 1000; }
string uuid() {
    static std::random_device rd; unsigned char b[16];
    for (int i = 0; i < 16; i += 4) { uint32_t v = rd(); memcpy(b + i, &v, 4); }
    b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
    char s[40]; snprintf(s, sizeof s, "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x", b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]);
    return s;
}
string readFile(const string& p) {
    string out; FILE* f = fopen(p.c_str(), "rb"); if (!f) return out;
    char b[65536]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) out.append(b, n);
    fclose(f); return out;
}
bool writeFile(const string& p, const string& d) {
    string t = p + ".tmp"; FILE* f = fopen(t.c_str(), "wb"); if (!f) return false;
    bool ok = fwrite(d.data(), 1, d.size(), f) == d.size(); ok = fflush(f) == 0 && ok; fsync(fileno(f)); ok = fclose(f) == 0 && ok;
    if (!ok) { unlink(t.c_str()); return false; }
    return rename(t.c_str(), p.c_str()) == 0;
}
bool exists(const string& p) { struct stat s; return stat(p.c_str(), &s) == 0; }
int64_t fileSize(const string& p) { struct stat s; return stat(p.c_str(), &s) == 0 ? s.st_size : 0; }
void makeDirs(const string& p) { for (size_t i = 1; i <= p.size(); i++) if (i == p.size() || p[i] == '/') mkdir(p.substr(0, i).c_str(), 0755); }
string trim(const string& s) { size_t a = s.find_first_not_of(" \t\r\n"); return a == string::npos ? "" : s.substr(a, s.find_last_not_of(" \t\r\n") - a + 1); }
vector<string> split(const string& s, char c) { vector<string> o; string w; for (char x : s) { if (x == c) { o.push_back(w); w.clear(); } else w += x; } o.push_back(w); return o; }
string join(const vector<string>& v, const string& w) { string o; for (auto& s : v) if (!s.empty()) { if (!o.empty()) o += w; o += s; } return o; }
vector<uint32_t> runes(const string& s) {
    vector<uint32_t> o; o.reserve(s.size());
    for (size_t i = 0; i < s.size();) {
        unsigned char c = s[i]; int n = c < 0x80 ? 0 : c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : -1;
        if (n < 0) { i++; continue; }
        uint32_t r = n == 0 ? c : c & (0x3F >> n); i++;
        for (int k = 0; k < n && i < s.size() && (s[i] & 0xC0) == 0x80; k++) r = r << 6 | (s[i++] & 0x3F);
        o.push_back(r);
    }
    return o;
}
string utf8(uint32_t c) {
    string o;
    if (c < 0x80) o += char(c); else if (c < 0x800) { o += char(0xC0 | c >> 6); o += char(0x80 | (c & 63)); }
    else if (c < 0x10000) { o += char(0xE0 | c >> 12); o += char(0x80 | (c >> 6 & 63)); o += char(0x80 | (c & 63)); }
    else { o += char(0xF0 | c >> 18); o += char(0x80 | (c >> 12 & 63)); o += char(0x80 | (c >> 6 & 63)); o += char(0x80 | (c & 63)); }
    return o;
}
string cut(const string& s, size_t n) { size_t i = 0, k = 0; while (i < s.size()) { if ((s[i] & 0xC0) != 0x80 && k++ == n) break; i++; } return s.substr(0, i); }
static uint32_t bare(uint32_t c) {
    if (c < 0x80) return c >= 'A' && c <= 'Z' ? c + 32 : c;
    static const std::map<uint32_t, char> m = [] {
        std::map<uint32_t, char> m; auto add = [&](const char* s, char to) { for (auto r : runes(s)) m[r] = to; };
        add("áàâäãåāăąÁÀÂÄÃÅĀĂĄ", 'a'); add("éèêëēėęěÉÈÊËĒĖĘĚ", 'e'); add("íìîïīįıÍÌÎÏĪĮİ", 'i'); add("óòôöõøōőÓÒÔÖÕØŌŐ", 'o'); add("úùûüūůűųÚÙÛÜŪŮŰŲ", 'u');
        add("çćčÇĆČ", 'c'); add("ñńňÑŃŇ", 'n'); add("śšşŚŠŞ", 's'); add("žźżŽŹŻ", 'z'); add("ýÿÝ", 'y'); add("łŁ", 'l'); add("ğĞ", 'g'); add("řŘ", 'r'); add("ťŤ", 't'); add("ďđĎĐ", 'd'); return m;
    }();
    auto i = m.find(c); if (i != m.end()) return i->second;
    if ((c >= 0x391 && c <= 0x3A9) || (c >= 0x410 && c <= 0x42F)) return c + 32;
    return c;
}
string fold(const string& s) { string o; for (auto r : runes(s)) if (r < 0x300 || r > 0x36F) o += utf8(bare(r)); return o; }
string urlEncode(const string& s) { string o; char b[4]; for (unsigned char c : s) if (isalnum(c) || strchr("-._~", c)) o += c; else { snprintf(b, 4, "%%%02X", c); o += b; } return o; }
string plain(const string& h) {
    string t; bool in = false; string tag;
    for (size_t i = 0; i < h.size(); i++) {
        char c = h[i];
        if (c == '<') { in = true; tag.clear(); continue; }
        if (in) { if (c == '>') { in = false; string k; for (char x : tag) { if (x == ' ') break; k += tolower(x); } if (k == "/p" || k == "/div" || k == "/li" || k.rfind("br", 0) == 0 || (k.size() == 3 && k[1] == 'h')) t += '\n'; } else tag += c; continue; }
        if (c == '&') {
            size_t e = h.find(';', i);
            if (e != string::npos && e - i < 10) {
                string n = h.substr(i + 1, e - i - 1); static const std::map<string, string> known = {{"amp", "&"}, {"lt", "<"}, {"gt", ">"}, {"quot", "\""}, {"apos", "'"}, {"nbsp", " "}, {"hellip", "…"}, {"laquo", "«"}, {"raquo", "»"}, {"mdash", "—"}, {"ndash", "–"}};
                if (n[0] == '#') { uint32_t v = n[1] == 'x' || n[1] == 'X' ? strtoul(n.c_str() + 2, 0, 16) : strtoul(n.c_str() + 1, 0, 10); t += utf8(v == 160 ? 32 : v); i = e; continue; }
                auto k = known.find(n); if (k != known.end()) { t += k->second; i = e; continue; }
            }
        }
        if (c == '\r' || c == '\n' || c == '\t') c = ' ';
        t += c;
    }
    vector<string> out; for (auto& l : split(t, '\n')) { string w; for (char c : l) if (c != ' ' || (!w.empty() && w.back() != ' ')) w += c; w = trim(w); if (!w.empty()) out.push_back(w); }
    return join(out, "\n");
}

string str(const json& j, const char* k, const string& d) { if (!j.is_object()) return d; auto i = j.find(k); return i != j.end() && i->is_string() ? i->get<string>() : d; }
double num(const json& j, const char* k, double d) { if (!j.is_object()) return d; auto i = j.find(k); return i != j.end() && i->is_number() ? i->get<double>() : d; }
bool yes(const json& j, const char* k) { if (!j.is_object()) return false; auto i = j.find(k); return i != j.end() && i->is_boolean() && i->get<bool>(); }
json parse(const string& s) { return json::parse(s, nullptr, false); }

static string lang = "es"; static json words;
void setLanguage(const string& c) { static const std::set<string> all = {"en", "de", "fr", "it", "pt", "ca"}; lang = all.count(c) ? c : "es"; words = json(); if (lang != "es") { Asset a = asset(lang + ".json"); words = parse(string((const char*)a.data, a.size)); } }
const string& language() { return lang; }
string tr(const string& k) { return words.is_object() ? str(words, k.c_str(), k) : k; }
/// What the server answers: its numbers are not part of the text.
string trKnown(const string& k) { if (words.is_object() && words.contains(k)) return tr(k); string t; vector<string> n; for (size_t i = 0; i < k.size();) if (isdigit((unsigned char)k[i])) { string d; while (i < k.size() && isdigit((unsigned char)k[i])) d += k[i++]; n.push_back(d); t += "{}"; } else t += k[i++]; return !n.empty() && words.is_object() && words.contains(t) ? tr(t, n) : k; }
string tr(const string& k, const vector<string>& w) { string t = tr(k), o; size_t n = 0; for (size_t i = 0; i < t.size(); i++) if (t[i] == '{' && i + 1 < t.size() && t[i + 1] == '}') { if (n < w.size()) o += w[n++]; i++; } else o += t[i]; return o; }

static string sign() { return lang == "en" || lang == "it" || lang == "pt" ? "%" : " %"; }
string percent(double p) { int n = p >= 1 ? 100 : p <= 0 || p != p ? 0 : std::min(99, std::max(1, int(p * 100 + .5))); return std::to_string(n) + sign(); }
string decimal(double v) { int t = int(v * 10 + .5); return std::to_string(t / 10) + (lang == "en" ? "." : ",") + std::to_string(t % 10); }
string share(double p) { return decimal(std::max(.1, p * 100)) + sign(); }
string duration(double s) { if (s < 60) return tr("menos de 1 min"); int t = int(s / 60 + .5), h = t / 60, m = t % 60; return join({h ? std::to_string(h) + " h" : "", m ? tr("{} min", {std::to_string(m)}) : ""}, " "); }
string sizeText(double b) {
    if (b < 1048576) return tr("{} KB", {std::to_string(b > 0 ? std::max(1, int(b / 1024 + .5)) : 0)});
    double m = b / 1048576; if (m >= 10 && m < 1023) return tr("{} MB", {std::to_string(int(m + .5))});
    bool g = m >= 1023; int t = int((g ? m / 1024 : m) * 10 + .5); string w = std::to_string(t / 10);
    if (t % 10) w += string(lang == "en" ? "." : ",") + std::to_string(t % 10);
    return tr(g ? "{} GB" : "{} MB", {w});
}
static string dayText(const tm& t) { char b[40]; snprintf(b, sizeof b, "%04d-%02d-%02d", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday); return b; }
string dayOf(int64_t ms) { time_t t = ms / 1000; tm l; localtime_r(&t, &l); return dayText(l); }
string today() { return dayOf(nowMs()); }
string addDays(const string& d, int n) { tm t{}; if (sscanf(d.c_str(), "%d-%d-%d", &t.tm_year, &t.tm_mon, &t.tm_mday) != 3) return d; t.tm_year -= 1900; t.tm_mon--; t.tm_mday += n; t.tm_hour = 12; time_t x = timegm(&t); tm o; gmtime_r(&x, &o); return dayText(o); }
int tzMinutes() { time_t t = time(nullptr); tm l; localtime_r(&t, &l); return int(l.tm_gmtoff / 60); }
string monthName(int m, bool whole) { auto v = split(tr(whole ? "enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre" : "ene feb mar abr may jun jul ago sep oct nov dic"), ' '); return m >= 1 && m <= int(v.size()) ? v[m - 1] : ""; }
string niceDay(const string& d) { int n = d.size() >= 10 ? atoi(d.c_str() + 8) : 0, m = d.size() >= 10 ? atoi(d.c_str() + 5) : 0; string k = monthName(m, true), t = std::to_string(n); const string& l = language(); return l == "en" ? k + " " + t : l == "de" ? t + ". " + k : l == "fr" || l == "it" ? t + (l == "fr" && n == 1 ? "er " : " ") + k : l == "ca" && !k.empty() && strchr("ao", k[0]) ? t + " d'" + k : t + " de " + k; }
int daysBetween(const string& a, const string& b) { auto day = [](const string& d) { tm t{}; if (sscanf(d.c_str(), "%d-%d-%d", &t.tm_year, &t.tm_mon, &t.tm_mday) != 3) return int64_t(0); t.tm_year -= 1900; t.tm_mon--; t.tm_hour = 12; return int64_t(timegm(&t) / 86400); }; return int(day(b) - day(a)); }
bool isGenre(const string& c) { static const std::set<string> batch = {"update", "updates", "actualizacion", "actualizaciones", "nuevo", "nuevos", "nueva", "nuevas", "novedades", "otros", "varios", "sin", "categoria", "lote", "pack", "libros", "books", "epub", "pdf", "descargas", "pendientes", "temp", "misc", "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre", "de"}; for (auto& w : split(fold(c), ' ')) { bool l = false; for (unsigned char k : w) if (isalpha(k) || k > 127) l = true; if (l && !batch.count(w)) return true; } return false; }
string lately(double ms) { string d = dayOf(int64_t(ms)), t = today(); if (d == t) return tr("hoy"); if (d == addDays(t, -1)) return tr("ayer"); return std::to_string(atoi(d.c_str() + 8)) + " " + monthName(atoi(d.c_str() + 5), false) + " " + d.substr(0, 4); }

// ---- Threads
// Never taken down: the threads are still waiting on them when the app closes, and taking them down would wait for the threads.
static std::mutex& mx = *new std::mutex; static std::condition_variable& cv = *new std::condition_variable; static auto& todo = *new std::deque<function<function<void()>()>>; static auto& back = *new std::deque<function<void()>>; static int going = 0;
function<std::shared_ptr<void>()> keeper;
// Whom the answer being seen to is for: what it asks in turn is for the same one, whatever is on screen by then.
static const std::thread::id home = std::this_thread::get_id(); static std::shared_ptr<void>& owner = *new std::shared_ptr<void>;
static std::shared_ptr<void> whose() { if (std::this_thread::get_id() != home) return nullptr; return owner ? owner : keeper ? keeper() : nullptr; }
static function<void()> kept(std::shared_ptr<void> who, function<void()> f) { if (!who) return f; return [who, f] { struct Back { std::shared_ptr<void> was = owner; ~Back() { owner = was; } } b; owner = who; f(); }; }
void onMain(function<void()> f) { f = kept(whose(), std::move(f)); std::lock_guard<std::mutex> l(mx); back.push_back(std::move(f)); }
void later(function<function<void()>()> f) {
    // Whoever asked stays until the answer is seen to, and goes away on the main thread like everything on screen.
    struct Job { function<function<void()>()> f; std::shared_ptr<void> who; function<void()> r; }; auto j = std::make_shared<Job>(); j->f = std::move(f); j->who = whose();
    function<function<void()>()> w = [j]() -> function<void()> { try { j->r = j->f(); } catch (std::exception& e) { fprintf(stderr, "trabajo: %s\n", e.what()); } return [j] { if (j->r) kept(j->who, j->r)(); }; }; j.reset();
    static bool started = false;
    { std::lock_guard<std::mutex> l(mx); todo.push_back(std::move(w)); going++; }
    if (!started) { started = true; for (int i = 0; i < 3; i++) std::thread([] {
        for (;;) {
            function<function<void()>()> w; { std::unique_lock<std::mutex> l(mx); cv.wait(l, [] { return !todo.empty(); }); w = std::move(todo.front()); todo.pop_front(); }
            function<void()> r = w(); w = nullptr;
            std::lock_guard<std::mutex> l(mx); if (r) back.push_back(std::move(r)); going--;
        } }).detach(); }
    cv.notify_one();
}
bool attend() { std::deque<function<void()>> b; { std::lock_guard<std::mutex> l(mx); b.swap(back); } for (auto& f : b) try { f(); } catch (std::exception& e) { fprintf(stderr, "vuelta: %s\n", e.what()); } return !b.empty(); }
bool busy() { std::lock_guard<std::mutex> l(mx); return going > 0 || !back.empty(); }
