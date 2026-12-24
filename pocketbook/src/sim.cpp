// The PocketBook that is not there: reads what a finger would do and writes down what the screen would show.
#include "ui.h"
#include <unistd.h>
#include <zlib.h>
#include <random>
#include <set>
#include <algorithm>
static bool monkey = false;
struct Sim : Plat {
    vector<uint8_t> last; string dir; int bright = 40;
    int W0 = 1264, H0 = 1680; Sim() { if (auto* e = getenv("LEER_PANTALLA")) sscanf(e, "%dx%d", &W0, &H0); w = W0; h = H0; dir = getenv("LEER_CASA") ? getenv("LEER_CASA") : "/tmp/leer-pb"; makeDirs(dir); last.assign(size_t(w) * h, 255); }
    void show(const uint8_t* g, int, int, int, int, Ink) override { for (size_t i = 0; i < last.size(); i++) { int v = (g[i] + 8) / 17; last[i] = uint8_t(v * 17); } }
    bool connect(bool) override { return !getenv("LEER_SIN_RED"); }
    int light() override { return bright; } void setLight(int v) override { bright = v; } int warmth() override { return 30; }
    void quit() override { if (!monkey) exit(0); } string home() override { return dir; } string language() override { return getenv("LEER_IDIOMA") ? getenv("LEER_IDIOMA") : "es"; } int battery() override { return 82; } void turnScreen(int n) override { w = n ? H0 : W0; h = n ? W0 : H0; }
    void save(const string& p) {
        string raw; for (int y = 0; y < h; y++) { raw += '\0'; raw.append((const char*)&last[size_t(y) * w], w); } uLongf n = compressBound(raw.size()); string z(n, 0); compress2((Bytef*)&z[0], &n, (const Bytef*)raw.data(), raw.size(), 6); z.resize(n);
        string o("\x89PNG\r\n\x1a\n", 8); auto be = [](uint32_t v) { return string{char(v >> 24), char(v >> 16), char(v >> 8), char(v)}; }; auto part = [&](const string& t, const string& d) { o += be(uint32_t(d.size())); string b = t + d; o += b + be(uint32_t(crc32(0, (const Bytef*)b.data(), uInt(b.size())))); };
        part("IHDR", be(w) + be(h) + string("\x08\0\0\0\0", 5)); part("IDAT", z); part("IEND", ""); writeFile(p, o);
    }
};
static void settle(int ms = 15000) { int quiet = 0; for (int i = 0; i < ms / 10 && quiet < 6; i++) { appTick(); quiet = busy() ? 0 : quiet + 1; usleep(10000); } appTick(); }
// The words on screen are found by what was drawn: each label with its place.
vector<std::pair<string, Rect>>& words();
static bool find(const string& t, int& x, int& y, int nth) { auto& v = words(); for (int exact = 1; exact >= 0; exact--) { int n = 0; for (auto& e : v) if (exact ? e.first == t : e.first.find(t) != string::npos) if (n++ == nth) { x = e.second.x + e.second.w / 2; y = e.second.y + e.second.h / 2; return true; } } return false; }
/// Touches at random, to see what breaks: `mono <seed> <times>`. Also tells of words that go off the screen or over others.
static void play(Sim* s, unsigned seed, int times) {
    monkey = true; std::mt19937 g(seed); auto any = [&](int n) { return int(g() % unsigned(std::max(1, n))); }; std::set<string> told; const vector<string> not_ = {"Cerrar sesión", "Olvidar", "Salir de la app", "Añadir otra cuenta", "Entrar", "Borrar para siempre", "Desactivar", "Cerrar las demás"};
    for (int i = 0; i < times; i++) {
        int k = any(100); auto v = words(); string did;
        if (k < 62 && !v.empty()) { auto e = v[size_t(any(int(v.size())))]; bool skip = false; for (auto& n : not_) if (e.first.find(n) != string::npos) skip = true; if (skip) continue; int x = e.second.x + e.second.w / 2, y = e.second.y + e.second.h / 2; did = "«" + e.first + "»"; appDown(x, y); if (any(8) == 0) { did += " mantenido"; appHold(x, y); } appUp(x, y); }
        else if (k < 76) { int x = any(s->w), y = any(s->h); did = "@" + std::to_string(x * 1000 / s->w) + "," + std::to_string(y * 1000 / s->h); appDown(x, y); if (any(4) == 0) { did += " mantenido"; appHold(x, y); int a = any(s->w), b = any(s->h); if (any(2)) { appMove(a, b); x = a; y = b; } } appUp(x, y); }
        else if (k < 84) { int x = any(s->w), y = any(s->h), b = any(s->h); did = "arrastra"; appDown(x, y); appMove(x, (y + b) / 2); appUp(x, b); }
        else if (k < 95) { Key q = vector<Key>{Key::next, Key::prev, Key::back, Key::back, Key::menu}[size_t(any(5))]; did = "tecla " + std::to_string(int(q)); appKey(q, false); }
        else { extern void typeIn(const string&); extern void typeEnd(); did = "escribe"; for (int n = any(6); n >= 0; n--) typeIn(vector<string>{"a", "ñ", "1", " ", "faro", "\"", "€", "0"}[size_t(any(8))]); if (any(2)) typeEnd(); }
        fprintf(stderr, "%d %s\n", i, did.c_str()); if (any(6) == 0) settle(4000); else for (int n = 0; n < 3; n++) { appTick(); usleep(2000); }
        for (auto& e : words()) if ((e.second.x < -2 || e.second.r() > s->w + 2) && told.insert(e.first).second) { printf("SE SALE: «%s» %d..%d tras %s\n", e.first.c_str(), e.second.x, e.second.r(), did.c_str()); s->save("sale-" + std::to_string(seed) + "-" + std::to_string(told.size()) + ".png"); }
    }
    settle(); monkey = false; printf("mono %u: acabado\n", seed);
}
int main() {
    if (!getenv("LEER_INTRO")) setenv("LEER_SIN_INTRO", "1", 1);
    auto* s = new Sim; plat = s; appStart(); appPaint(); settle(); char b[4096]; int bad = 0;
    while (fgets(b, sizeof b, stdin)) {
        string l = trim(b); if (l.empty() || l[0] == '#') continue; size_t sp = l.find(' '); string c = l.substr(0, sp), a = sp == string::npos ? "" : l.substr(sp + 1); int x, y;
        auto lost = [&] { printf("FALLO: no está «%s»\n", a.c_str()); bad++; s->save("fallo-" + std::to_string(bad) + ".png"); };
        if (c == "foto") s->save(a); else if (c == "toca" || c == "manten") { if (sscanf(a.c_str(), "@%d,%d", &x, &y) == 2) { x = s->w * x / 1000; y = s->h * y / 1000; } else { int nth = 0; size_t h = a.rfind(" #"); if (h != string::npos) { nth = atoi(a.c_str() + h + 2) - 1; a = a.substr(0, h); } if (!find(a, x, y, nth)) { lost(); continue; } } appDown(x, y); if (c == "manten") appHold(x, y); appUp(x, y); settle(); }
        else if (c == "arrastra") { int x2, y2, h = 0; sscanf(a.c_str(), "%d,%d %d,%d %d", &x, &y, &x2, &y2, &h); appDown(s->w * x / 1000, s->h * y / 1000); if (h) appHold(s->w * x / 1000, s->h * y / 1000); appMove(s->w * (x + x2) / 2000, s->h * (y + y2) / 2000); appUp(s->w * x2 / 1000, s->h * y2 / 1000); settle(); }
        else if (c == "escribe") { for (auto r : runes(a)) { extern void typeIn(const string&); typeIn(utf8(r)); } settle(); } else if (c == "intro") { extern void typeEnd(); typeEnd(); settle(); }
        else if (c == "tecla") { appKey(a == "sig" ? Key::next : a == "ant" ? Key::prev : a == "menu" ? Key::menu : a == "inicio" ? Key::home : Key::back, false); settle(); } else if (c == "espera") { usleep(atoi(a.c_str()) * 1000); settle(); }
        else if (c == "ve") { if (find(a, x, y, 0)) printf("bien: %s\n", a.c_str()); else lost(); } else if (c == "nove") { if (find(a, x, y, 0)) { printf("FALLO: sigue «%s»\n", a.c_str()); bad++; } else printf("bien: no está %s\n", a.c_str()); }
        else if (c == "mono") { sscanf(a.c_str(), "%d %d", &x, &y); play(s, unsigned(x), y); } else if (c == "palabras") { for (auto& w : words()) printf("  [%s] %d,%d\n", w.first.c_str(), w.second.x * 1000 / s->w, w.second.y * 1000 / s->h); } else printf("¿%s?\n", c.c_str());
        fflush(stdout);
    }
    appLeave(); settle(3000); printf(bad ? "%d fallos\n" : "todo bien\n", bad); _exit(bad ? 1 : 0);
}
