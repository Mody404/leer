// The device itself: the screen, the buttons, the light and the network, through the library every PocketBook carries.
// It is looked up when it starts, so that one file serves models with older and newer systems.
#include "ui.h"
#include <dlfcn.h>
#include <unistd.h>
#include <cstring>
namespace {
struct icanvas { int width, height, scanline, depth, clipx1, clipx2, clipy1, clipy2; unsigned char* addr; };
void* lib = nullptr;
string place() { const char* e = getenv("LEER_CASA"); return e ? e : "/mnt/ext1/applications/leer-datos"; }
template <class F> F* fn(const char* n) { return lib ? (F*)dlsym(lib, n) : nullptr; }
#define CALL(name, type, ...) ([&] { static auto f = fn<type>(#name); if (f) f(__VA_ARGS__); }())
enum { INIT = 21, EXIT = 22, SHOW = 23, HIDE = 24, KEYDOWN = 25, KEYUP = 26, KEYREPEAT = 28, UP = 29, DOWN = 30, MOVE = 31, LONG = 34, HOLD = 35, DRAG = 44, FOREGROUND = 151, BACKGROUND = 152 };
bool shownOnce = false, inFront = true; int fingerX, fingerY; int64_t fingerAt = 0, lastAsk = 0; bool finger = false, long_ = false, holding[64];
void tick();
void again(int ms) { CALL(SetHardTimer, void(const char*, void (*)(), int), "leer", tick, ms); }
void tick() { if (finger && !long_ && nowMs() - fingerAt > 480) { long_ = true; appHold(fingerX, fingerY); } if (inFront && shownOnce) appTick(); else attend(); again(finger || busy() ? 40 : 90); }

bool over = false;
void finish() { if (over) return; over = true; appLeave(); for (int i = 0; i < 300 && busy(); i++) { attend(); usleep(10000); } }
struct Device : Plat {
    Device() { static auto sw = fn<int()>("ScreenWidth"), sh = fn<int()>("ScreenHeight"); w = sw ? sw() : 1264; h = sh ? sh() : 1680; }
    void show(const uint8_t* g, int, int, int, int, Ink how) override {
        static auto get = fn<icanvas*()>("GetCanvas"); icanvas* c = get ? get() : nullptr; if (!c || !c->addr) return; int cw = std::min(c->width, w), ch = std::min(c->height, h);
        for (int y = 0; y < ch; y++) { const uint8_t* s = g + size_t(y) * w; unsigned char* d = c->addr + size_t(y) * c->scanline;
            if (c->depth == 8) memcpy(d, s, cw); else if (c->depth == 24) for (int x = 0; x < cw; x++) d[3 * x] = d[3 * x + 1] = d[3 * x + 2] = s[x]; else if (c->depth == 32) for (int x = 0; x < cw; x++) { d[4 * x] = d[4 * x + 1] = d[4 * x + 2] = s[x]; d[4 * x + 3] = 255; } else if (c->depth == 4) for (int x = 0; x + 1 < cw; x += 2) d[x / 2] = (s[x] & 0xF0) | (s[x + 1] >> 4); }
        if (how == Ink::full) CALL(FullUpdate, void()); else if (how == Ink::quick && fn<void(int, int, int, int)>("DynamicUpdate")) CALL(DynamicUpdate, void(int, int, int, int), 0, 0, w, h); else CALL(PartialUpdate, void(int, int, int, int), 0, 0, w, h);
    }
    bool on() { static auto q = fn<int()>("QueryNetwork"); return !q || (q() & 0xF00) != 0; }
    bool connect(bool ask) override {
        if (on()) return true; static auto n = fn<int(const char*)>("NetConnect"), s = fn<int(const char*)>("NetConnectSilent");
        // Without being asked, once in a while and without windows: waking the radio takes long and uses the battery.
        if (!ask) { if (nowMs() - lastAsk < 300000 || !s) return false; lastAsk = nowMs(); return s(nullptr) == 0 && on(); } lastAsk = nowMs(); return n && n(nullptr) == 0;
    }
    int battery() override { static auto f = fn<int()>("GetBatteryPower"); return f ? f() : 100; }
    int light() override { static auto f = fn<int()>("GetFrontlightState"); if (!f) return -1; int v = f(); return v < 0 ? 0 : std::min(v, 100); }
    void setLight(int v) override { CALL(SetFrontlightState, void(int), v <= 0 ? -1 : v); }
    int warmth() override { static auto f = fn<int()>("GetFrontlightColor"); if (!f) return -1; int v = f(); return v < 0 || v > 100 ? -1 : v; }
    void setWarmth(int v) override { CALL(SetFrontlightColor, void(int), v); }
    void quit() override { finish(); CALL(CloseApp, void()); }
    string language() override { static auto f = fn<const char*()>("currentLang"); const char* l = f ? f() : nullptr; string s = l ? string(l).substr(0, 2) : "en"; for (auto k : {"es", "en", "de", "fr", "it", "pt", "ca"}) if (s == k) return s; return "en"; }
    string model() override { static auto f = fn<char*()>("GetDeviceModel"), v = fn<char*()>("GetSoftwareVersion"); const char *m = f ? f() : nullptr, *s = v ? v() : nullptr; return string(m && *m ? m : "PocketBook") + (s && *s ? string(" ") + s : ""); }
    string home() override { return place(); }
    // While something comes, or the pages turn by themselves, the device must not go to sleep.
    void awake(bool on) override { CALL(iv_sleepmode, void(int), on ? 0 : 1); }
    void turnScreen(int n) override { static auto q = fn<int()>("GetOrientation"); static int first = q ? q() : 0; bool up = first == 0 || first == 3; CALL(SetOrientation, void(int), n && up ? n : first); static auto sw = fn<int()>("ScreenWidth"), sh = fn<int()>("ScreenHeight"); w = sw ? sw() : w; h = sh ? sh() : h; }
    string shared() override { if (!exists("/mnt/ext1")) return place() + "/copias"; for (auto n : {"/mnt/ext1/Ratona", "/mnt/ext1/Solapa", "/mnt/ext1/Leer"}) if (exists(n)) return n; return "/mnt/ext1/Ratona"; /* what the app was called before: the copies are there */ }
};
void key(int k, bool held) { switch (k) { case 0x17: appKey(Key::menu, held); break; case 0x18: case 0x1c: appKey(Key::prev, held); break; case 0x19: case 0x1d: appKey(Key::next, held); break; case 0x1a: plat->quit(); break; case 0x1b: appKey(Key::back, held); break; } }
int handle(int t, int a, int b) {
    switch (t) {
    case INIT: CALL(SetPanelType, void(int), 0); plat = new Device; appStart(); again(60); break;
    case SHOW: inFront = true; if (!shownOnce) { shownOnce = true; appPaint(); } else appPaint(); break;
    case FOREGROUND: inFront = true; appReturn(); break;
    case HIDE: case BACKGROUND: inFront = false; appLeave(); break;
    case EXIT: finish(); break;
    case DOWN: finger = true; long_ = false; fingerAt = nowMs(); fingerX = a; fingerY = b; appDown(a, b); return 1;
    case MOVE: case DRAG: if (finger) { fingerX = a; fingerY = b; appMove(a, b); if (long_) appTick(); } return 1;
    case LONG: case HOLD: if (finger && !long_) { long_ = true; appHold(fingerX, fingerY); appTick(); } return 1;
    case UP: if (finger) { finger = false; appUp(a, b); appTick(); } return 1;
    case KEYDOWN: if (a >= 0 && a < 64) holding[a] = false; return 1;
    case KEYREPEAT: if (a >= 0 && a < 64 && !holding[a]) { holding[a] = true; key(a, true); appTick(); } return 1;
    case KEYUP: if (a < 0 || a >= 64 || !holding[a]) { key(a, false); appTick(); } return 1;
    }
    return 0;
}
}
int main() {
    // When closing, everything is saved by then; what a thread may still be using is left as it is.
    atexit([] { _exit(0); });
    // What went wrong the last time, for whoever has to look into it.
    string d = place(); makeDirs(d); if (!freopen((d + "/registro.txt").c_str(), "w", stderr)) return 1; setvbuf(stderr, nullptr, _IOLBF, 0);
    lib = dlopen("libinkview.so", RTLD_NOW | RTLD_GLOBAL); if (!lib) { fprintf(stderr, "inkview: %s\n", dlerror()); return 1; }
    auto run = fn<void(int (*)(int, int, int))>("InkViewMain"); if (!run) { fprintf(stderr, "sin InkViewMain\n"); return 1; } CALL(OpenScreen, void()); run(handle); return 0;
}
