// The model of the app without its screens, told what to do line by line. See prueba-sincro.py.
#include "model.h"
#include <iostream>
#include <unistd.h>
static int64_t ahead = 0; static bool net = true; static string casa;
extern "C++" int64_t real() asm("__real__Z5nowMsv"); extern "C++" int64_t wrapped() asm("__wrap__Z5nowMsv"); int64_t wrapped() { return real() + ahead; }
struct None : Plat { None() { w = 600; h = 800; } void show(const uint8_t*, int, int, int, int, Ink) override {} bool connect(bool) override { return net; } void quit() override {} string home() override { return casa; } };
bool attend(); bool busy();
static void settle() { for (int quiet = 0; quiet < 4; usleep(3000)) { attend(); quiet = busy() ? 0 : quiet + 1; } }
int main() {
    plat = new None; string l;
    while (std::getline(std::cin, l)) {
        json j = parse(l), o = json::object(); string c = str(j, "c"), id = str(j, "id"); bool wait = !yes(j, "ya");
        if (c == "casa") { casa = str(j, "d"); me.clockSure = false; me.load(); } else if (c == "quien") { me.conf["server"] = str(j, "server"); me.conf["token"] = str(j, "token"); me.conf["user"] = {{"id", num(j, "n")}}; me.save("conf"); me.load(); }
        else if (c == "reloj") ahead = int64_t(num(j, "ms")); else if (c == "red") net = yes(j, "si"); else if (c == "sitio") me.setPlace(id, str(j, "l"), num(j, "p"), yes(j, "fin"));
        else if (c == "abre") { auto r = std::make_shared<json>(); me.openPlace(id, [r](json n, json b) { *r = {{"now", n}, {"before", b}}; }); settle(); o = *r; }
        else if (c == "sync") { me.sync(); me.syncOwn(); } else if (c == "marca") me.mark(j["m"]); else if (c == "desmarca") me.unmark(str(j, "b"), id); else if (c == "marcas") me.fetchMarks(id, [] {});
        else if (c == "quiero") me.wish(j["b"], yes(j, "si")); else if (c == "opina") me.say(j["b"], j["o"]); else if (c == "plan") me.setPlan(id, str(j, "u")); else if (c == "leido") me.read(j["b"], real() - 60000, real(), 0, .1);
        if (wait) settle(); if (c == "di") o = {{"own", me.own}, {"places", me.places}, {"marks", me.marks}, {"up", me.up}, {"sessions", me.sessions}, {"token", str(me.conf, "token")}};
        std::cout << o.dump() << std::endl;
    }
    _exit(0);
}
