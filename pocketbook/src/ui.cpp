#include "ui.h"
#include <cmath>
double unit = 2.2; Plat* plat = nullptr;
static vector<std::pair<string, Rect>> shown; vector<std::pair<string, Rect>>& words() { return shown; }

void Ui::zone(Rect r, Act t, Act h) {
    if (dry || (!t && !h)) return;
    int x0 = std::max(r.x, view.x), y0 = std::max(r.y, view.y), x1 = std::min(r.r(), view.r()), y1 = std::min(r.b(), view.b());
    if (x1 > x0 && y1 > y0) zones.push_back({{x0, y0, x1 - x0, y1 - y0}, t, h});
}
int Ui::height(const function<void()>& f) { bool d = dry; int y0 = y; dry = true; f(); int n = y - y0; y = y0; dry = d; return n; }
void Ui::textAt(int tx, int ty, const string& s, Style st) { int z = pt(st.size); if (seen({tx, ty, 1, z * 2})) drawText(c, tx, ty, s, st.face, z, st.ink); }
int Ui::text(const string& s, Style st, int most, int al) {
    if (s.empty()) return 0; int z = pt(st.size), lh = z * 135 / 100, wide = 0;
    for (auto& l : wrap(s, st.face, z, w, most)) { int n = textWidth(l, st.face, z); wide = std::max(wide, n); textAt(x + (al == 1 ? (w - n) / 2 : al == 2 ? w - n : 0), y, l, st); y += lh; }
    return wide;
}
void Ui::card(const function<void()>& f, double pad) {
    int p = pt(pad), a = p, b = p, fr = firstRow, lr = lastRow; firstRow = lastRow = -1; int h = height([&] { int y0 = y; inset(p, p, f); if (firstRow == y0) a = std::min(p, pt(6)); if (lastRow == y) b = std::min(p, pt(6)); }) + a + b; Rect r{x, y, w, h};
    if (seen(r)) c.round(r, pt(18), Tone::surface);
    bool s = onSurface; onSurface = true; y += a; inset(p, p, f); y = r.b(); onSurface = s; firstRow = fr; lastRow = lr;
}
void Ui::inset(int l, int r, const function<void()>& f) { x += l; w -= l + r; f(); x -= l; w += l + r; }
void Ui::columns(const vector<int>& ws, int g, const vector<function<void()>>& ps, int al) {
    int x0 = x, w0 = w, y0 = y, given = 0, free = 0; for (int v : ws) { if (v > 0) given += v; else free++; }
    int rest = free ? (w0 - given - g * int(ws.size() - 1)) / free : 0, tall = 0; vector<int> hs;
    for (size_t i = 0; i < ps.size(); i++) { w = ws[i] > 0 ? ws[i] : rest; hs.push_back(height(ps[i])); tall = std::max(tall, hs.back()); }
    int at = x0; for (size_t i = 0; i < ps.size(); i++) { x = at; w = ws[i] > 0 ? ws[i] : rest; y = y0 + (al == 1 ? (tall - hs[i]) / 2 : 0); ps[i](); at += w + g; }
    x = x0; w = w0; y = y0 + tall;
}
void Ui::heading(const string& s, Act more) { int y0 = y, z = pt(16), k = pt(17), room = more ? z + pt(4) : 0; inset(0, room, [&] { text(s, Type::head, 2); }); if (more) { int n = textWidth(wrap(s, Face::bold, k, w - room, 2).back(), Face::bold, k), at = y - k * 135 / 100 + pt(4); if (seen({x, at, 1, z})) c.mask(x + n + pt(4), at, icon("chevron-right", z, 2.4), Tone::quiet); zone({x, y0 - pt(10), w, y - y0 + pt(20)}, more); } }
void Ui::buttonAt(Rect r, const string& s, const string& ic, Kind k, Act tap, bool on) {
    if (seen(r)) {
        uint8_t ink = k == main && on ? Tone::onInk : on ? Tone::ink : Tone::line; Style st = k == quiet ? Type::subStrong : Type::strong; st.ink = ink; int z = pt(18), g = ic.empty() ? 0 : z + pt(8);
        if (k != quiet) c.round(r, r.h / 2, k == main && on ? Tone::ink : onSurface ? Tone::soft : Tone::surface);
        int sz = pt(st.size), full = textWidth(s, st.face, sz), room = r.w - g - pt(16); if (full > room) sz = std::max(sz * 8 / 10, sz * room / full - 1); auto l = wrap(s, st.face, sz, room, 1); string t = l.empty() ? "" : l[0]; int n = textWidth(t, st.face, sz), at = k == quiet ? r.x : r.x + (r.w - n - g) / 2;
        if (g) c.mask(at, r.y + (r.h - z) / 2, icon(ic, z, 2.2), ink);
        drawText(c, at + g, r.y + (r.h - sz * 135 / 100) / 2, t, st.face, sz, ink);
    }
    if (on) zone(r, tap);
}
void Ui::button(const string& s, const string& ic, Kind k, Act tap, bool on) { Rect r{x, y, w, pt(k == quiet ? 44 : 50)}; if (k == quiet) r.w = std::min(w, textWidth(s, Face::bold, pt(15)) + (ic.empty() ? 0 : pt(26)) + pt(20)); buttonAt(r, s, ic, k, tap, on); y += r.h; }
void Ui::iconAt(Rect r, const string& ic, Act tap, bool on, bool framed) { if (seen(r)) { if (framed) c.round(r, r.h / 2, onSurface ? Tone::soft : Tone::surface); int z = pt(23); c.mask(r.x + (r.w - z) / 2, r.y + (r.h - z) / 2, icon(ic, z), on ? Tone::ink : Tone::line); } if (on) zone(r, tap); }
void Ui::field(const string& v, const string& hint, Act tap, const string& ic, Act clear, bool secret, bool active) {
    Rect r{x, y, w, pt(52)}; bool ground = onSurface; if (active) pen = r.b();
    if (seen(r)) {
        c.round(r, pt(16), ground ? Tone::soft : Tone::surface); if (active) c.frame(r, pt(16), pt(1.6), Tone::ink);
        int at = r.x + pt(16), z = pt(17); if (!ic.empty()) { c.mask(at, r.y + pt(16), icon(ic, pt(20)), Tone::quiet); at += pt(30); }
        string t = v, was; if (secret) { t.clear(); for (size_t i = 0; i < runes(v).size(); i++) t += "•"; }
        int room = r.r() - at - pt(clear ? 48 : 16); Rect old = c.clip; Rect in{std::max(old.x, at), std::max(old.y, r.y), std::min(old.r(), at + room) - std::max(old.x, at), std::min(old.b(), r.b()) - std::max(old.y, r.y)};
        if (in.w > 0 && in.h > 0) { c.clip = in; if (!active) { auto l = wrap(t.empty() ? hint : t, Face::sans, z, room, 1); (t.empty() ? was : t) = l.empty() ? "" : l[0]; } int n = textWidth(t, Face::sans, z), dx = n > room - pt(4) ? room - pt(4) - n : 0; drawText(c, at + dx, r.y + (r.h - z * 135 / 100) / 2, t.empty() && !active ? was : t, Face::sans, z, t.empty() ? 0x77 : Tone::ink); if (active) c.fill({at + dx + n + pt(1), r.y + pt(14), pt(1.6), r.h - pt(28)}, Tone::ink); c.clip = old; }
    }
    zone(r, tap); if (clear && !v.empty()) iconAt({r.r() - pt(48), r.y, pt(48), r.h}, "x", clear);
    y += r.h;
}
void Ui::segmented(const vector<string>& ns, int at, function<void(int)> pick) {
    Rect r{x, y, w, pt(44)}; int n = int(ns.size()); if (seen(r)) c.round(r, r.h / 2, Tone::soft);
    for (int i = 0; i < n; i++) { Rect p{r.x + r.w * i / n, r.y, r.w * (i + 1) / n - r.w * i / n, r.h}; if (seen(p)) { if (i == at) { c.round({p.x + pt(3), p.y + pt(3), p.w - pt(6), p.h - pt(6)}, p.h / 2, Tone::ink); } int z = pt(14.5); auto l = wrap(ns[i], Face::bold, z, p.w - pt(12), 1); int t = textWidth(l[0], Face::bold, z); drawText(c, p.x + (p.w - t) / 2, p.y + (p.h - z * 135 / 100) / 2, l[0], Face::bold, z, i == at ? Tone::onInk : Tone::ink); } zone(p, [=] { pick(i); }); }
    y += r.h;
}
void Ui::toggle(const string& s, bool on, Act tap, const string& under) {
    int y0 = y, k = pt(50); auto in = [&] { inset(0, k + pt(12), [&] { text(s, Type::body); if (!under.empty()) text(under, Type::foot); }); }; y += std::max(pt(9), (pt(46) - height(in)) / 2); in(); y += pt(9); int h = std::max(y - y0, pt(46)); y = y0 + h; if (firstRow < 0) firstRow = y0; lastRow = y;
    Rect t{x + w - k, y0 + (h - pt(28)) / 2, k, pt(28)}; if (seen(t)) { c.round(t, t.h / 2, on ? Tone::ink : Tone::line); int d = t.h - pt(6); c.round({on ? t.r() - d - pt(3) : t.x + pt(3), t.y + pt(3), d, d}, d / 2, Tone::surface); }
    zone({x, y0, w, h}, tap);
}
void Ui::row(const string& ic, const string& s, const string& under, Act tap, const string& v, bool chev) {
    int y0 = y, l = ic.empty() ? 0 : pt(36), rr = (chev && tap ? pt(22) : 0), vw = v.empty() ? 0 : std::min(w / 2, textWidth(v, Face::sans, pt(15)) + pt(12)); auto in = [&] { inset(l, rr + vw, [&] { text(s, Type::body, 3); if (!under.empty()) text(under, Type::foot, 4); }); }; y += std::max(pt(11), (pt(50) - height(in)) / 2); in(); y += pt(11); int h = std::max(y - y0, pt(50)); y = y0 + h; if (firstRow < 0) firstRow = y0; lastRow = y; Rect r{x, y0, w, h};
    if (seen(r)) { if (l) c.mask(x, y0 + (h - pt(22)) / 2, icon(ic, pt(22)), Tone::leaf); if (vw) { auto t = wrap(v, Face::sans, pt(15), vw, 1)[0]; textAt(r.r() - rr - textWidth(t, Face::sans, pt(15)), y0 + (h - pt(20)) / 2, t, Type::sub); } if (rr) c.mask(r.r() - pt(18), y0 + (h - pt(18)) / 2, icon("chevron-right", pt(18), 2.4), 0x88); }
    zone(r, tap);
}
void Ui::stepper(const string& s, const string& v, Act less, Act more) {
    int h = pt(52), b = pt(44), vw = pt(76), y0 = y; Rect r{x, y0, w, h}; if (seen(r)) { auto l = wrap(s, Face::sans, pt(17), w - 2 * b - vw - pt(8), 1); textAt(x, y0 + (h - pt(23)) / 2, l[0], Type::body); int n = textWidth(v, Face::medium, pt(16)); textAt(r.r() - b - vw + (vw - n) / 2, y0 + (h - pt(22)) / 2, v, Type::callout); }
    iconAt({r.r() - 2 * b - vw, y0 + pt(4), b, b}, "minus", less, true, true); iconAt({r.r() - b, y0 + pt(4), b, b}, "plus", more, true, true); y += h; if (firstRow < 0) firstRow = y0; lastRow = y;
}
void Ui::slider(const string& s, double v, function<void(double)> set, const string& val) {
    int y0 = y; textAt(x, y, s, Type::body); if (!val.empty()) textAt(x + w - textWidth(val, Face::sans, pt(15)), y + pt(2), val, Type::sub); y += pt(26); Rect r{x, y, w, pt(40)};
    if (seen(r)) { int m = r.y + r.h / 2, d = pt(24), at = r.x + int((r.w - d) * std::min(1.0, std::max(0.0, v))); c.round({r.x, m - pt(3), r.w, pt(6)}, pt(3), Tone::line); c.round({r.x, m - pt(3), at - r.x + d / 2, pt(6)}, pt(3), Tone::ink); c.round({at, m - d / 2, d, d}, d / 2, Tone::ink); }
    int half = pt(12); zone(r, [=] { extern int lastX; set(std::min(1.0, std::max(0.0, double(lastX - r.x - half) / std::max(1, r.w - 2 * half)))); }); y += r.h; (void)y0;
}
void Ui::meter(Rect r, double v) { if (!seen(r)) return; c.round(r, r.h / 2, Tone::line); if (v > 0) c.round({r.x, r.y, std::max(r.h, int(r.w * std::min(1.0, v))), r.h}, r.h / 2, Tone::leaf); }
void Ui::line(int l) { Rect r{x + l, y, w - l, std::max(1, pt(.8))}; if (seen(r)) c.fill(r, Tone::soft); y += r.h; }
void Ui::blank(const string& ic, const string& t, const string& s, const string& a, Act tap) {
    gap(36); int z = pt(42); if (seen({x, y, w, z})) c.mask(x + (w - z) / 2, y, icon(ic, z, 1.4), Tone::quiet); y += z + pt(14); inset(pt(24), pt(24), [&] { text(t, Type::title3, 0, 1); gap(6); if (!s.empty()) text(s, Type::sub, 0, 1); });
    if (!a.empty()) { gap(16); int n = std::min(w, textWidth(a, Face::bold, pt(16)) + pt(56)); buttonAt({x + (w - n) / 2, y, n, pt(50)}, a, "", main, tap); y += pt(50); } gap(28);
}
void Ui::tag(const string& s, const string& ic, bool dark) { int z = pt(12.5), n = textWidth(s, Face::bold, z) + pt(38), h = pt(28); Rect r{x + w - n, y, n, h}; if (seen(r)) { uint8_t k = dark ? Tone::onInk : Tone::ink; c.round(r, h / 2, dark ? Tone::ink : Tone::soft); c.mask(r.x + pt(10), r.y + (h - pt(13)) / 2, icon(ic, pt(13), 2.6), k); drawText(c, r.x + pt(28), r.y + (h - z * 135 / 100) / 2, s, Face::bold, z, k); } y += h; }
void Ui::chips(const vector<string>& s, function<bool(int)> on, function<void(int)> tap) {
    int at = x, h = pt(42), z = pt(14.5), g = pt(8); for (size_t i = 0; i < s.size(); i++) { bool o = on(int(i)); int n = std::min(w, textWidth(s[i], Face::bold, z) + pt(o ? 50 : 32)); if (at + n > x + w && at > x) { at = x; y += h + g; } Rect r{at, y, n, h}; if (seen(r)) { c.round(r, h / 2, o ? Tone::ink : onSurface ? Tone::soft : Tone::surface); int d = pt(16); if (o) { c.mask(r.x + d, r.y + (h - pt(14)) / 2, icon("check", pt(14), 2.8), Tone::onInk); d += pt(18); } drawText(c, r.x + d, r.y + (h - z * 135 / 100) / 2, s[i], Face::bold, z, o ? Tone::onInk : Tone::ink); } int k = int(i); zone(r, [=] { tap(k); }); at += n + g; } y += h;
}

// ---- The app: tabs, pages, menus and keyboard
namespace {
std::unique_ptr<Canvas> cv; vector<vector<Page>> stacks; int now = 0; vector<Page> over; vector<Ui::Zone> zones; bool dirty = true; Ink how = Ink::full; int sinceFull = 0;
string said; int64_t saidAt = 0; struct { bool on = false; string title; vector<Choice> list; size_t from = 0, to = 0; vector<size_t> were; } mn; struct { bool on = false; string title, text, yes; Act act; } qu;
struct { string* into = nullptr; function<void()> each, done; bool secret = false, shift = false, signs = false, accent = false, more = false, follow = true; } kb;
Rect bodyR; bool pressed = false, moved = false, held = false; int dx, dy, lx, ly;
struct Tab { const char *icon, *name; }; const Tab tabs[] = {{"book-open", "Leyendo"}, {"layers", "Descubrir"}, {"library", "Biblioteca"}, {"circle-arrow-down", "Descargas"}, {"chart-no-axes-column", "Recap"}};
void turnMenu(int d) { if (d > 0 && mn.to < mn.list.size()) { mn.were.push_back(mn.from); mn.from = mn.to; } else if (d < 0 && !mn.were.empty()) { mn.from = mn.were.back(); mn.were.pop_back(); } app::redraw(); }
void add(Ui& u) { zones.insert(zones.end(), u.zones.begin(), u.zones.end()); }
void keyboard(Canvas& c) {
    int h = pt(268), y0 = c.h - h, g = pt(5), kh = pt(54); Ui u(c, {0, y0, c.w, h}); c.fill({0, y0, c.w, h}, Tone::soft); c.fill({0, y0, c.w, pt(1)}, Tone::line); u.zone({0, y0, c.w, h}, [] {});
    auto put = [](const string& s) { *kb.into += s; kb.shift = kb.accent = false; kb.follow = true; if (kb.each) kb.each(); app::redraw(Ink::quick); };
    auto key = [&](Rect r, const string& s, const string& ic, bool dark, Act a) { c.round(r, pt(8), dark ? Tone::ink : Tone::surface); uint8_t k = dark ? Tone::onInk : Tone::ink; if (!ic.empty()) { int z = pt(22); c.mask(r.x + (r.w - z) / 2, r.y + (r.h - z) / 2, icon(ic, z), k); } else { int z = pt(s.size() > 4 ? 15 : 20), n = textWidth(s, Face::medium, z); drawText(c, r.x + (r.w - n) / 2, r.y + (r.h - z * 135 / 100) / 2, s, Face::medium, z, k); } u.zone({r.x - g / 2, r.y - g / 2, r.w + g, r.h + g}, a); };
    vector<string> rows = kb.signs && kb.more ? vector<string>{"[]{}<>\\|~^", "$€£%*`´°ºª", ".,?!¿¡'\"+="} : kb.signs ? vector<string>{"1234567890", "@#-_/:;()&", ".,?!¿¡'\"+="} : kb.accent ? vector<string>{"áàâäãéèêëí", "ïîóòôöõúùü", "çñ·ßœæå«»"} : vector<string>{"qwertyuiop", "asdfghjklñ", "zxcvbnm"};
    for (int j = 0; j < 3; j++) {
        auto r = runes(rows[j]); int y = y0 + pt(10) + j * (kh + g), n = int(r.size()), side = j == 2 ? pt(62) : 0, kw = (c.w - 2 * pt(8) - 2 * side - (n - 1) * g) / n, at = pt(8) + side;
        if (j == 2) { if (kb.signs) key({pt(8), y, side - g, kh}, kb.more ? "123" : "#+=", "", false, [] { kb.more = !kb.more; app::redraw(Ink::quick); }); else key({pt(8), y, side - g, kh}, "", "arrow-big-up", kb.shift, [] { kb.shift = !kb.shift; app::redraw(Ink::quick); }); key({c.w - pt(8) - side + g, y, side - g, kh}, "", "delete", false, [] { string& s = *kb.into; while (!s.empty() && (s.back() & 0xC0) == 0x80) s.pop_back(); if (!s.empty()) s.pop_back(); kb.follow = true; if (kb.each) kb.each(); app::redraw(Ink::quick); }); }
        for (auto k : r) { string s = utf8(k); if (kb.shift && k < 128) s = string(1, char(toupper(int(k)))); else if (kb.shift && k > 0xDF && k < 0xFF) s = utf8(k - 32); else if (kb.shift && k == 0x153) s = "Œ"; key({at, y, kw, kh}, s, "", false, [=] { put(s); }); at += kw + g; }
    }
    int y = y0 + pt(10) + 3 * (kh + g), a = pt(66); key({pt(8), y, a, kh}, kb.signs ? "abc" : "123", "", false, [] { kb.signs = !kb.signs; kb.accent = kb.more = kb.shift = false; app::redraw(Ink::quick); }); key({pt(8) + a + g, y, a, kh}, kb.accent ? "abc" : "áéñ", "", kb.accent, [] { kb.accent = !kb.accent; kb.signs = false; app::redraw(Ink::quick); });
    int x = pt(8) + 2 * (a + g), e = pt(110); key({x, y, c.w - x - e - g - pt(8), kh}, language() == "en" ? "space" : tr("espacio"), "", false, [=] { put(" "); }); key({c.w - e - pt(8), y, e, kh}, "", "corner-down-left", true, [] { auto d = kb.done; app::stopTyping(); if (d) d(); }); add(u);
}
void frame(Canvas& c, Page p, bool sheet, bool tabsOn) {
    c.fill({0, 0, c.w, c.h}, Tone::page); int side = pt(20), wide = std::min(c.w, pt(680)), bx = (c.w - wide) / 2, barH = pt(56), foot = tabsOn ? pt(74) : 0, key = kb.into ? pt(268) : 0;
    bool deep = sheet || stacks[now].size() > 1; Rect bar{bx + side, pt(6), wide - 2 * side, barH}; Ui b(c, bar);
    string t = p->title(); bool big = p->big();
    if (deep) b.iconAt({bar.x - pt(8), bar.y + pt(5), pt(46), pt(46)}, sheet && !p->inside ? "x" : "chevron-left", [] { app::leave(); }, true, true);
    p->bar(b, bar); add(b); int left = deep ? bar.x + pt(38) : bar.x, right = bar.r(); for (auto& z : b.zones) if (z.r.x > left && z.r.x >= bar.x) right = std::min(right, z.r.x);
    // The title takes what the buttons leave.
    if (!big && !t.empty()) { int z = pt(17); auto l = wrap(t, Face::bold, z, 2 * (std::min(c.w / 2 - left, right - c.w / 2) - pt(8)), 1)[0]; drawText(c, (c.w - textWidth(l, Face::bold, z)) / 2, bar.y + (barH - z * 135 / 100) / 2, l, Face::bold, z, Tone::ink); }
    if (big) { double k = 31; while (k > 17 && textWidth(t, Face::titleBold, pt(k)) > right - bar.x - pt(10)) k--; drawText(c, bar.x, bar.y + pt(6 + (31 - k) * .7), t, Face::titleBold, pt(k), Tone::ink); }
    Ui tp(c, {bx + side, bar.b() + pt(4), wide - 2 * side, c.h}); p->top(tp); add(tp); int y0 = tp.y + (tp.y > bar.b() + pt(4) ? pt(10) : pt(2));
    int fh = 0; if (!kb.into) { Ui m(c, {bx + side, 0, wide - 2 * side, c.h}); fh = m.height([&] { p->bottom(m); }); if (fh) fh += pt(20); }
    bodyR = {0, y0, c.w, c.h - y0 - foot - fh - key}; c.clip = bodyR; Ui u(c, {bx + side, bodyR.y - p->scroll, wide - 2 * side, 0}); u.view = bodyR; int s = u.y; size_t had = shown.size(); u.gap(6); p->body(u); u.gap(20); p->tall = u.y - s;
    int most = std::max(0, p->tall - bodyR.h); int at = std::max(0, std::min(p->scroll, most));
    // What is being written stays above the keyboard.
    if (kb.into && kb.follow && u.pen >= 0) { int foot = u.pen - s, room = bodyR.h - pt(8); if (foot > at + room) at = foot - room; else if (foot - pt(52) < at) at = std::max(0, foot - pt(52)); at = std::min(at, most); } kb.follow = false;
    if (p->scroll != at) { p->scroll = at; shown.resize(had); c.fill(bodyR, Tone::page); Ui v(c, {bx + side, bodyR.y - p->scroll, wide - 2 * side, 0}); v.view = bodyR; v.gap(6); p->body(v); add(v); } else add(u);
    c.clip = {0, 0, c.w, c.h};
    if (most > 0) { int h = std::max(pt(40), bodyR.h * bodyR.h / p->tall), at = bodyR.y + (bodyR.h - h) * p->scroll / most; c.round({c.w - pt(7), at, pt(4), h}, pt(2), 0x88); }
    if (fh) { Ui m(c, {bx + side, c.h - foot - key - fh + pt(8), wide - 2 * side, fh}); p->bottom(m); add(m); }
    if (tabsOn && !key) {
        int tw = std::min(c.w - 2 * pt(16), pt(560)); Rect r{(c.w - tw) / 2, c.h - pt(70), tw, pt(62)}; c.round(r, r.h / 2, Tone::surface); c.frame(r, r.h / 2, std::max(1, pt(.7)), Tone::line); Ui u(c, r);
        for (int i = 0; i < 5; i++) { Rect k{r.x + pt(4) + (r.w - pt(8)) * i / 5, r.y + pt(4), (r.w - pt(8)) / 5, r.h - pt(8)}; bool on = i == now; if (on) c.round(k, k.h / 2, Tone::soft); int z = pt(24); c.mask(k.x + (k.w - z) / 2, k.y + pt(6), icon(tabs[i].icon, z, on ? 2.4 : 1.7), Tone::ink); string n = tr(tabs[i].name); Face f = on ? Face::bold : Face::medium; int s = pt(11.5), t = textWidth(n, Face::bold, s); if (t > k.w - pt(6)) s = s * (k.w - pt(6)) / t; drawText(c, k.x + (k.w - textWidth(n, f, s)) / 2, k.y + pt(32) + (pt(11.5) - s) * 11 / 10, n, f, s, Tone::ink); u.zone(k, [=] { app::tab(i); }); }
        add(u);
    }
}
} extern bool tabless; namespace {
void paint() {
    Canvas& c = *cv; c.clip = {0, 0, c.w, c.h}; zones.clear(); shown.clear(); Page p = app::current(); if (!p) return;
    if (p->fresh) { p->fresh = false; p->start(); }
    if (p->whole()) { Ui u(c, {0, 0, c.w, c.h}); p->paint(c, u); add(u); } else frame(c, p, !over.empty(), over.empty() && !tabless);
    if (kb.into) keyboard(c);
    auto veil = [&] { zones.clear(); shown.clear(); for (int y = 0; y < c.h; y += 2) for (int x = (y / 2) % 2; x < c.w; x += 2) c.px[size_t(y) * c.w + x] = 0x66; };
    if (mn.on) {
        veil(); Ui u(c, {0, 0, c.w, c.h}); u.zone(u.view, [] { mn.on = false; app::redraw(); }); int w = std::min(c.w - pt(48), pt(400)); size_t n = mn.list.size(), to = n;
        auto in = [&] {
            if (!mn.title.empty()) { u.gap(6); u.text(mn.title, Type::footStrong, 2); u.gap(6); }
            for (size_t i = mn.from; i < to; i++) { auto k = mn.list[i]; if (i > mn.from) u.line(); u.row(k.icon, k.text, "", [k] { mn.on = false; app::redraw(); if (k.act) k.act(); }, k.on ? "✓" : "", false); }
            // Those that do not fit are on the next page.
            if (mn.from || to < n) { size_t b = to; u.line(); int s = pt(46); u.iconAt({u.x + u.w / 2 - s - pt(14), u.y, s, s}, "arrow-up", [] { turnMenu(-1); }, mn.from > 0); u.iconAt({u.x + u.w / 2 + pt(14), u.y, s, s}, "arrow-down", [] { turnMenu(1); }, b < n); u.y += s; }
        };
        u.x = (c.w - w) / 2; u.w = w; auto tall = [&] { return u.height([&] { u.card(in); }); }; while (tall() > c.h - pt(40) && to > mn.from + 1) to--; mn.to = to; int h = tall(); u.y = std::max(pt(20), (c.h - h) / 2); Rect r{u.x, u.y, w, h}; u.zone(r, [] {}); u.card(in); c.frame(r, pt(18), pt(1.2), Tone::ink); add(u);
    } else if (qu.on) {
        veil(); Ui u(c, {0, 0, c.w, c.h}); u.zone(u.view, [] {}); int w = std::min(c.w - pt(60), pt(380)); auto in = [&] { u.text(qu.title, Type::head, 4, 1); u.gap(6); if (!qu.text.empty()) u.text(qu.text, Type::sub, 10, 1); u.gap(16); u.button(qu.yes, "", Ui::main, [] { qu.on = false; app::redraw(); auto a = qu.act; if (a) a(); }); u.gap(8); u.button(tr("Cancelar"), "", Ui::second, [] { qu.on = false; app::redraw(); }); };
        u.x = (c.w - w) / 2; u.w = w; int h = u.height([&] { u.card(in, 20); }); u.y = (c.h - h) / 2; Rect r{u.x, u.y, w, h}; u.card(in, 20); c.frame(r, pt(18), pt(1.2), Tone::ink); add(u);
    }
    if (!said.empty()) { int z = pt(15), n = std::min(c.w - pt(40), textWidth(said, Face::bold, z) + pt(40)); auto l = wrap(said, Face::bold, z, n - pt(36), 3); int h = int(l.size()) * z * 135 / 100 + pt(24), y = c.h - pt(96) - h; Rect r{(c.w - n) / 2, y, n, h}; c.round(r, pt(20), Tone::ink); for (size_t i = 0; i < l.size(); i++) drawText(c, (c.w - textWidth(l[i], Face::bold, z)) / 2, y + pt(12) + int(i) * z * 135 / 100, l[i], Face::bold, z, Tone::onInk); }
}
void scrollBy(int d) { Page p = app::current(); if (!p) return; int s = std::max(0, std::min(p->scroll + d, std::max(0, p->tall - bodyR.h))); if (s != p->scroll) { p->scroll = s; app::redraw(); } }
}
bool tabless = false; static vector<Page> gone;
namespace app {
void redraw(Ink h) { if (!dirty || int(h) > int(how)) how = h; dirty = true; }
Page current() { return !over.empty() ? over.back() : stacks.empty() ? nullptr : stacks[now].back(); }
void root(vector<Page> t) { stopTyping(); for (auto& s : stacks) gone.insert(gone.end(), s.begin(), s.end()); gone.insert(gone.end(), over.begin(), over.end()); stacks.clear(); over.clear(); for (auto& p : t) stacks.push_back({p}); now = 0; redraw(Ink::full); }
void go(Page p) { stopTyping(); p->inside = !over.empty(); (over.empty() ? stacks[now] : over).push_back(p); redraw(); }
void present(Page p) { stopTyping(); if (p->whole()) said.clear(); over.push_back(p); redraw(); }
void leave() { stopTyping(); Page p = current(); if (!p || !p->closes()) return; if (!over.empty()) over.pop_back(); else if (stacks[now].size() > 1) stacks[now].pop_back(); else return; gone.push_back(p); p->end(); if (auto n = current()) n->back(); redraw(p->whole() ? Ink::full : Ink::page); }
void tab(int i) { stopTyping(); if (i >= int(stacks.size())) return; for (auto& p : over) p->end(); if (i == now) for (size_t k = 1; k < stacks[now].size(); k++) stacks[now][k]->end(); gone.insert(gone.end(), over.begin(), over.end()); over.clear(); if (i == now) gone.insert(gone.end(), stacks[now].begin() + 1, stacks[now].end()); if (i == now && stacks[now].size() > 1) stacks[now].resize(1); else if (i == now) current()->scroll = 0; now = i; current()->back(); redraw(); }
int tab() { return now; }
void say(const string& s) { said = s; saidAt = nowMs(); redraw(); }
void menu(const string& t, vector<Choice> c) { mn = {true, t, std::move(c), 0, 0, {}}; redraw(); }
void ask(const string& t, const string& x, const string& y, Act a) { qu = {true, t, x, y, a}; redraw(); }
void type(string* s, function<void()> e, function<void()> d, bool sec) { kb = {s, e, d, sec}; redraw(); }
bool typing(const string* s) { return kb.into == s; }
void stopTyping() { if (kb.into) { kb.into = nullptr; redraw(); } }
}
// ---- What is seen on opening the app: the flap folds over the book of the logo, and its name appears. In few steps, for the ink. A touch goes past it.
static int64_t introAt = 0; static int introStep = -1; static bool introDone = false;
static void logo(Canvas& c, double f, bool named) {
    int h = std::min(c.w, c.h) / 5, w = h * 200 / 280, nw = h * 176 / 92, nh = nw * 202 / 652, gap = h * 20 / 92, x = (c.w - (named ? w + gap + nw : w)) / 2, y = (c.h - h) / 2; double a = std::abs(f), g = std::max(0., f), e = 200 - 100 * f, t = 26 + 54 * a, b = 254 - 54 * a; char s[700];
    c.fill({0, 0, c.w, c.h}, 255); string head = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 300 280\" width=\"300\" height=\"280\"><path fill=\"#000000\" d=\"";
    snprintf(s, sizeof s, "M0 20Q0 0 20 0L180 0Q200 0 200 20L200 30L%.1f %.1fL%.1f %.1fL200 250L200 260Q200 280 180 280L20 280Q0 280 0 260Z\"/></svg>", 200 - 30 * g, 30 + 16 * g, 200 - 30 * g, 250 - 16 * g); c.mask(x, y, shape(head + s, w * 3 / 2, h), 0x11);
    snprintf(s, sizeof s, "M200 26L200 254L%.1f %.1fQ%.1f %.1f %.1f %.1fL%.1f %.1fQ%.1f %.1f %.1f %.1fZ\"/></svg>", e + 14.1 * f, b + 7.6 * a, e, b, e, b - 16 * a, e, t + 16 * a, e, t, e + 14.1 * f, t - 7.6 * a); c.mask(x, y, shape(head + s, w * 3 / 2, h), 0x99);
    if (named) { Asset n = asset("nombre.svg"); string v((const char*)n.data, n.size); size_t i = v.find("#1C1C1A"); if (i != string::npos) v.replace(i, 7, "#000000"); c.mask(x + w + gap, y + (h - nh) / 2 + nh / 12, shape(v, nw, nh), 0x11); }
}
/// Whether it still goes on.
static bool intro() {
    if (introDone) return false; if (!introAt) { if (getenv("LEER_SIN_INTRO")) { introDone = true; return false; } introAt = nowMs(); }
    static const struct { int at; double fold; bool named; } steps[] = {{0, -1, false}, {400, -.4, false}, {600, .5, false}, {800, 1, false}, {1100, 1, true}}; int64_t t = nowMs() - introAt; if (t > 2000) { introDone = true; app::redraw(Ink::full); return false; }
    int n = 0; for (int i = 0; i < 5; i++) if (t >= steps[i].at) n = i; if (n == introStep) return true; introStep = n;
    Canvas c(plat->w, plat->h); logo(c, steps[n].fold, steps[n].named); plat->show(c.px.data(), 0, 0, c.w, c.h, n ? Ink::page : Ink::full); return true;
}
static bool skipIntro() { if (introDone || !introAt) return false; introDone = true; app::redraw(Ink::full); return true; }
void appPaint() { if (!cv) cv = std::make_unique<Canvas>(plat->w, plat->h); how = Ink::full; dirty = true; appTick(); }
static void appTick_() {
    // Those left behind go once nobody is in the middle of one of them.
    gone.clear(); if (!keeper) keeper = [] { return std::shared_ptr<void>(app::current()); };
    attend(); if (auto p = app::current()) p->tick(); if (!said.empty() && nowMs() - saidAt > 3500) { said.clear(); app::redraw(); }
    if (!cv || intro() || !dirty) return; if (cv->w != plat->w || cv->h != plat->h) cv = std::make_unique<Canvas>(plat->w, plat->h); Ink h = how; dirty = false; how = Ink::quick; paint(); 
    // The greys leave traces: now and then everything is put on anew.
    if (h != Ink::quick && ++sinceFull > 12) h = Ink::full; if (h == Ink::full) sinceFull = 0;
    plat->show(cv->px.data(), 0, 0, cv->w, cv->h, h);
}
int lastX, lastY;
static void appDown_(int x, int y) { if (skipIntro()) return; lastX = x; lastY = y; pressed = true; moved = held = false; dx = lx = x; dy = ly = y; }
static void appMove_(int x, int y) { if (!pressed) return; lx = x; ly = y; if (std::hypot(x - dx, y - dy) > pt(14)) moved = true; if (held && app::current()) app::current()->drag(dx, dy, x, y); }
static void appHold_(int x, int y) { if (!pressed || moved || held) return; held = true; for (size_t i = zones.size(); i--;) if (zones[i].r.has(x, y)) { auto z = zones[i]; if (z.hold) { z.hold(); return; } auto p = app::current(); /* a slow finger still touches what only knows of touches */ if (z.tap && (mn.on || qu.on || (p && !p->whole()))) held = false; break; } }
static void appUp_(int x, int y) {
    if (!pressed) return; appMove_(x, y); pressed = false; if (held) { if (app::current()) app::current()->drop(x, y); return; }
    if (!moved) { for (size_t i = zones.size(); i--;) if (zones[i].r.has(dx, dy)) { auto z = zones[i]; if (z.tap) { z.tap(); return; } } app::stopTyping(); return; }
    int mx = x - dx, my = y - dy; if (mn.on && std::abs(my) > std::abs(mx)) turnMenu(my < 0 ? 1 : -1); if (mn.on || qu.on) return; Page p = app::current(); if (!p) return;
    if (p->whole()) { p->swipe(mx, my); return; }
    if (std::abs(my) > std::abs(mx)) scrollBy(-my); else if (mx > pt(60) && dx < pt(60)) app::leave(); else p->swipe(mx, my);
}
static void appKey_(Key k, bool h) {
    if (skipIntro()) return;
    if (mn.on || qu.on) { if (k == Key::back || k == Key::menu) { mn.on = qu.on = false; app::redraw(); } else if (mn.on && (k == Key::next || k == Key::prev)) turnMenu(k == Key::next ? 1 : -1); return; }
    // Back puts the keyboard away first: what has been written is still there.
    if (k == Key::back && kb.into) { app::stopTyping(); return; }
    Page p = app::current(); if (!p || p->key(k)) return;
    if (k == Key::next) scrollBy(bodyR.h * 85 / 100); else if (k == Key::prev) scrollBy(-bodyR.h * 85 / 100); else if (k == Key::back) { if (over.empty() && stacks[now].size() < 2) { if (now) app::tab(0); else if (h) plat->quit(); } else app::leave(); } else if (k == Key::home) { if (over.empty() && stacks[now].size() < 2 && !now) plat->quit(); else app::tab(0); }
}
void typeIn(const string& s) { if (kb.into) { *kb.into += s; kb.follow = true; if (kb.each) kb.each(); app::redraw(Ink::quick); } }
void typeEnd() { if (kb.into) { auto d = kb.done; app::stopTyping(); if (d) d(); } }
// Whatever goes wrong in a screen stays there: the app never closes for it.
template <class F> static void safely(const char* what, F f) { try { f(); } catch (std::exception& e) { fprintf(stderr, "%s: %s\n", what, e.what()); } }
void appDown(int x, int y) { safely("dedo", [&] { appDown_(x, y); }); } void appMove(int x, int y) { safely("dedo", [&] { appMove_(x, y); }); } void appHold(int x, int y) { safely("dedo", [&] { appHold_(x, y); }); } void appUp(int x, int y) { safely("dedo", [&] { appUp_(x, y); }); }
void appKey(Key k, bool h) { safely("tecla", [&] { appKey_(k, h); }); } void appTick() { safely("pantalla", [] { appTick_(); }); }
