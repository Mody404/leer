#include "gfx.h"
#include <cmath>
#include <mupdf/fitz.h>
#include <mutex>
#include <thread>
#include <ft2build.h>
#include FT_FREETYPE_H

static std::mutex locks[FZ_LOCK_MAX];
fz_context* fz() {
    static fz_context* first = [] { static fz_locks_context l{nullptr, [](void*, int i) { locks[i].lock(); }, [](void*, int i) { locks[i].unlock(); }}; auto c = fz_new_context(nullptr, &l, 48 << 20); fz_register_document_handlers(c); fz_set_aa_level(c, 8); return c; }();
    static thread_local fz_context* mine = nullptr; static std::thread::id main = std::this_thread::get_id();
    if (std::this_thread::get_id() == main) return first;
    if (!mine) mine = fz_clone_context(first);
    return mine;
}

void Canvas::dot(int x, int y, uint8_t c, int a) { if (!clip.has(x, y) || a <= 0) return; uint8_t& p = px[size_t(y) * w + x]; p = uint8_t(p + (int(c) - p) * a / 255); }
void Canvas::fill(Rect r, uint8_t c) {
    int x0 = std::max(r.x, clip.x), x1 = std::min(r.r(), clip.r()), y0 = std::max(r.y, clip.y), y1 = std::min(r.b(), clip.b());
    if (x1 > x0) for (int y = y0; y < y1; y++) memset(&px[size_t(y) * w + x0], c, x1 - x0);
}
static int cover(double d) { return int(std::min(1.0, std::max(0.0, .5 - d)) * 255); }
void Canvas::round(Rect r, int rad, uint8_t c) {
    rad = std::min(rad, std::min(r.w, r.h) / 2); if (rad <= 0) return fill(r, c);
    fill({r.x, r.y + rad, r.w, r.h - 2 * rad}, c); fill({r.x + rad, r.y, r.w - 2 * rad, rad}, c); fill({r.x + rad, r.b() - rad, r.w - 2 * rad, rad}, c);
    for (int j = 0; j < rad; j++) for (int i = 0; i < rad; i++) { int a = cover(std::hypot(rad - i - .5, rad - j - .5) - rad); if (!a) continue; dot(r.x + i, r.y + j, c, a); dot(r.r() - 1 - i, r.y + j, c, a); dot(r.x + i, r.b() - 1 - j, c, a); dot(r.r() - 1 - i, r.b() - 1 - j, c, a); }
}
void Canvas::frame(Rect r, int rad, int t, uint8_t c) {
    rad = std::min(rad, std::min(r.w, r.h) / 2);
    fill({r.x + rad, r.y, r.w - 2 * rad, t}, c); fill({r.x + rad, r.b() - t, r.w - 2 * rad, t}, c); fill({r.x, r.y + rad, t, r.h - 2 * rad}, c); fill({r.r() - t, r.y + rad, t, r.h - 2 * rad}, c);
    for (int j = 0; j < rad; j++) for (int i = 0; i < rad; i++) { double d = std::hypot(rad - i - .5, rad - j - .5); int a = std::min(cover(d - rad), cover(rad - t - d)); if (!a) continue; dot(r.x + i, r.y + j, c, a); dot(r.r() - 1 - i, r.y + j, c, a); dot(r.x + i, r.b() - 1 - j, c, a); dot(r.r() - 1 - i, r.b() - 1 - j, c, a); }
}
void Canvas::mask(int x, int y, const Pic& m, uint8_t c) { for (int j = 0; j < m.h; j++) for (int i = 0; i < m.w; i++) if (int a = m.px[size_t(j) * m.w + i]) dot(x + i, y + j, c, a); }
void Canvas::picture(Rect r, const Pic& p, int rad) {
    for (int j = 0; j < r.h; j++) for (int i = 0; i < r.w; i++) {
        int a = 255; int dx = std::max(rad - i, i - (r.w - 1 - rad)), dy = std::max(rad - j, j - (r.h - 1 - rad));
        if (dx > 0 && dy > 0) a = cover(std::hypot(dx, dy) - rad);
        dot(r.x + i, r.y + j, p.px[size_t(j * p.h / r.h) * p.w + i * p.w / r.w], a);
    }
}
void Canvas::darken(Rect r, uint8_t c) { for (int y = std::max(r.y, clip.y); y < std::min(r.b(), clip.b()); y++) for (int x = std::max(r.x, clip.x); x < std::min(r.r(), clip.r()); x++) { uint8_t& p = px[size_t(y) * w + x]; p = uint8_t(p * c / 255); } }
void Canvas::invert(Rect r) { for (int y = std::max(r.y, 0); y < std::min(r.b(), h); y++) for (int x = std::max(r.x, 0); x < std::min(r.r(), w); x++) { uint8_t& p = px[size_t(y) * w + x]; p = 255 - p; } }

// ---- Letters
static FT_Library ft; static FT_Face faces[7];
static FT_Face face(Face f) {
    static const char* names[] = {"Inter-Regular.ttf", "Inter-Medium.ttf", "Inter-SemiBold.ttf", "Literata-Medium.ttf", "Literata-Bold.ttf", "Literata-Italic.ttf", "Inter-Medium.ttf"};
    if (!ft) FT_Init_FreeType(&ft);
    int i = int(f); if (!faces[i]) { Asset a = asset(names[i]); if (FT_New_Memory_Face(ft, a.data, a.size, 0, &faces[i])) { fprintf(stderr, "letra %s\n", names[i]); abort(); } }
    return faces[i];
}
/// Those that have what the letters of the app lack, each opened when it is first needed.
static FT_Face spare(uint32_t c) {
    static const char* names[] = {"NotoSerif-Regular.otf", "NotoSansSymbols2-Regular.otf", "NotoEmoji-Regular.ttf", "NotoSansSymbols-Regular.otf", "NotoSerifHebrew-Regular.otf", "NotoNaskhArabic-Regular.otf", "DroidSansFallback.ttf", "NotoSerifThai-Regular.otf", "NotoSerifDevanagari-Regular.otf"};
    static FT_Face open[sizeof names / sizeof *names]; static bool tried[sizeof names / sizeof *names];
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) { if (!tried[i]) { tried[i] = true; Asset a = asset(names[i]); if (!a.size || FT_New_Memory_Face(ft, a.data, a.size, 0, &open[i])) open[i] = nullptr; } if (open[i] && FT_Get_Char_Index(open[i], c)) return open[i]; } return nullptr;
}
struct Glyph { Pic p; int left, top, step; };
static const Glyph& glyph(Face f, int size, uint32_t c) {
    static std::map<uint64_t, Glyph> all; uint64_t k = uint64_t(f) << 52 | uint64_t(size) << 32 | c; auto i = all.find(k); if (i != all.end()) return i->second;
    if (all.size() > 6000) all.clear();
    FT_Face F = face(f); Glyph g{{}, 0, 0, 0}; if ((c >= 0x200B && c <= 0x200F) || (c >= 0xFE00 && c <= 0xFE0F)) return all[k] = g; // they only say how to join the others
    FT_UInt n = FT_Get_Char_Index(F, c); if (!n && c > 0x20) { if (FT_Face o = spare(c)) { F = o; n = FT_Get_Char_Index(F, c); } else n = FT_Get_Char_Index(F, 0xB7); } FT_Set_Pixel_Sizes(F, 0, size);
    if (!FT_Load_Glyph(F, n, FT_LOAD_RENDER | FT_LOAD_TARGET_LIGHT)) { auto& b = F->glyph->bitmap; g.p.w = b.width; g.p.h = b.rows; g.p.px.resize(b.width * b.rows); for (unsigned y = 0; y < b.rows; y++) memcpy(g.p.px.data() + y * b.width, b.buffer + y * b.pitch, b.width); g.left = F->glyph->bitmap_left; g.top = F->glyph->bitmap_top; g.step = int(F->glyph->advance.x >> 6); }
    return all[k] = g;
}
int textWidth(const string& s, Face f, int size) { int w = 0; for (auto r : runes(s)) w += glyph(f, size, r).step; return w; }
int ascent(Face, int size) { return size * 104 / 100; }
vector<std::pair<string, Rect>>& words();
/// Hebrew and Arabic are read from right to left: each stretch of them is turned round, as it is seen.
static vector<uint32_t> asSeen(const string& s) {
    auto r = runes(s); auto back = [](uint32_t c) { return (c >= 0x590 && c <= 0x8FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFC); }; auto digit = [](uint32_t c) { return (c >= '0' && c <= '9') || (c >= 0x660 && c <= 0x669); };
    for (size_t i = 0; i < r.size(); i++) if (back(r[i]) && !digit(r[i])) { size_t e = i; for (size_t k = i; k < r.size() && (back(r[k]) || r[k] <= 0x40 || r[k] == 0xA0); k++) if (back(r[k])) e = k; std::reverse(r.begin() + long(i), r.begin() + long(e) + 1); for (size_t k = i; k <= e; k++) if (digit(r[k])) { size_t z = k; while (z <= e && digit(r[z])) z++; std::reverse(r.begin() + long(k), r.begin() + long(z)); k = z; } i = e; }
    return r;
}
void drawText(Canvas& c, int x, int y, const string& s, Face f, int size, uint8_t ink) {
    { int m = y + size * 2 / 3; if (m >= c.clip.y && m < c.clip.b() && x < c.clip.r() && x >= c.clip.x - size) words().push_back({s, {x, y, textWidth(s, f, size), size * 4 / 3}}); }
    int b = y + ascent(f, size); for (auto r : asSeen(s)) { auto& g = glyph(f, size, r); if (x + g.step > c.clip.x - size && x < c.clip.r()) c.mask(x + g.left, b - g.top, g.p, ink); x += g.step; } }
vector<string> wrap(const string& s, Face f, int size, int width, int most) {
    vector<string> out; int space = glyph(f, size, ' ').step;
    for (auto& par : split(s, '\n')) {
        string line; int w = 0; bool any = false;
        for (auto& word : split(par, ' ')) {
            string x = word; int n = textWidth(x, f, size);
            if (any && w + space + n > width) { out.push_back(line); line.clear(); w = 0; any = false; }
            // One longer than the line is broken where it no longer fits.
            while (n > width) { string head; int h = 0; for (auto r : runes(x)) { int g = glyph(f, size, r).step; if (h + g > width && !head.empty()) break; head += utf8(r); h += g; } out.push_back(head); x = x.substr(head.size()); n = textWidth(x, f, size); }
            if (any) { line += ' '; w += space; }
            line += x; w += n; any = true;
            if (most > 0 && int(out.size()) > most) break;
        }
        out.push_back(line);
        if (most > 0 && int(out.size()) > most) break;
    }
    if (most > 0 && int(out.size()) > most) { out.resize(most); string& l = out.back(); auto r = runes(l); while (!r.empty() && textWidth(l + "…", f, size) > width) { r.pop_back(); l.clear(); for (auto c : r) l += utf8(c); } l = trim(l) + "…"; }
    return out;
}

// ---- Drawings
static Pic grey(fz_context* x, fz_pixmap* p) { Pic o; o.w = fz_pixmap_width(x, p); o.h = fz_pixmap_height(x, p); o.px.resize(size_t(o.w) * o.h); int st = fz_pixmap_stride(x, p), n = fz_pixmap_components(x, p); auto s = fz_pixmap_samples(x, p); for (int j = 0; j < o.h; j++) for (int i = 0; i < o.w; i++) o.px[size_t(j) * o.w + i] = s[j * st + i * n]; return o; }
Pic shape(const string& svg, int w, int h) {
    Pic out{w, h, vector<uint8_t>(size_t(w) * h, 0)}; fz_context* x = fz(); fz_buffer* b = nullptr; fz_image* im = nullptr; fz_pixmap* p = nullptr; fz_device* d = nullptr; fz_var(b); fz_var(im); fz_var(p); fz_var(d);
    fz_try(x) {
        b = fz_new_buffer_from_copied_data(x, (const unsigned char*)svg.data(), svg.size()); im = fz_new_image_from_svg(x, b, "", nullptr);
        p = fz_new_pixmap(x, fz_device_gray(x), w, h, nullptr, 0); fz_clear_pixmap_with_value(x, p, 255); d = fz_new_draw_device(x, fz_identity, p);
        fz_fill_image(x, d, im, fz_scale(w, h), 1, fz_default_color_params); fz_close_device(x, d); out = grey(x, p); for (auto& v : out.px) v = 255 - v;
    } fz_always(x) { fz_drop_device(x, d); fz_drop_pixmap(x, p); fz_drop_image(x, im); fz_drop_buffer(x, b); } fz_catch(x) { fprintf(stderr, "dibujo: %s\n", fz_caught_message(x)); }
    return out;
}
const Pic& icon(const string& name, int size, double weight) {
    static std::map<string, Pic> all; string k = name + "/" + std::to_string(size) + "/" + std::to_string(int(weight * 10)); auto i = all.find(k); if (i != all.end()) return i->second;
    bool solid = name.size() > 5 && name.compare(name.size() - 5, 5, ".fill") == 0; Asset a = asset((solid ? name.substr(0, name.size() - 5) : name) + ".svg"); Pic out{size, size, vector<uint8_t>(size_t(size) * size, 0)};
    string svg((const char*)a.data, a.size); auto put = [&](const string& from, const string& to) { size_t p = 0; while ((p = svg.find(from, p)) != string::npos) { svg.replace(p, from.size(), to); p += to.size(); } };
    put("currentColor", "#000000"); char w[24]; snprintf(w, sizeof w, "stroke-width=\"%.1f\"", weight); put("stroke-width=\"2\"", w); if (solid) put("fill=\"none\"", "fill=\"#000000\"");
    if (!a.size) fprintf(stderr, "falta el icono %s\n", name.c_str()); else out = shape(svg, size, size);
    return all[k] = out;
}
std::optional<Pic> decode(const string& data, int w, int h, bool fill) {
    fz_context* x = fz(); std::optional<Pic> out; fz_buffer* b = nullptr; fz_image* im = nullptr; fz_pixmap *p = nullptr, *q = nullptr; fz_device* d = nullptr; fz_var(b); fz_var(im); fz_var(p); fz_var(q); fz_var(d);
    fz_try(x) {
        b = fz_new_buffer_from_copied_data(x, (const unsigned char*)data.data(), data.size()); im = fz_new_image_from_buffer(x, b);
        double k = fill ? std::max(double(w) / im->w, double(h) / im->h) : std::min(double(w) / im->w, double(h) / im->h); double iw = im->w * k, ih = im->h * k; int cw = fill ? w : std::max(1, int(iw)), ch = fill ? h : std::max(1, int(ih));
        p = fz_new_pixmap(x, fz_device_gray(x), cw, ch, nullptr, 0); fz_clear_pixmap_with_value(x, p, 255); d = fz_new_draw_device(x, fz_identity, p);
        fz_fill_image(x, d, im, fz_make_matrix(iw, 0, 0, ih, (cw - iw) / 2, (ch - ih) / 2), 1, fz_default_color_params); fz_close_device(x, d); out = grey(x, p);
    } fz_always(x) { fz_drop_device(x, d); fz_drop_pixmap(x, p); fz_drop_image(x, im); fz_drop_buffer(x, b); } fz_catch(x) { out.reset(); }
    return out;
}
