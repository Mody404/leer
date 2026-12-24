#include "doc.h"
#include <mupdf/ucdn.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <regex>
static fz_font* fontFor(fz_context* x, const char* name, int bold, int italic, int) {
    string n = name; string base = n.find("Literata") != string::npos ? "Literata" : n.find("Inter") != string::npos ? "Inter" : n.find("Atkinson") != string::npos ? "Atkinson" : n.find("Nunito") != string::npos ? "Nunito" : ""; if (base.empty()) return nullptr;
    string f = base + "-" + (bold && italic && base == "Literata" ? "BoldItalic" : bold ? "Bold" : italic && base != "Nunito" ? "Italic" : "Regular") + ".ttf"; Asset a = asset(f); if (!a.size) return nullptr;
    fz_font* o = nullptr; fz_buffer* b = nullptr; fz_var(o); fz_var(b); fz_try(x) { b = fz_new_buffer_from_shared_data(x, a.data, a.size); o = fz_new_font_from_buffer(x, f.c_str(), b, 0, 0); fz_font_flags_t* fl = fz_font_flags(o); fl->is_bold = bold; fl->is_italic = italic; } fz_always(x) fz_drop_buffer(x, b); fz_catch(x) { o = nullptr; } return o;
}
// What the letters of the reader lack is taken from others: Greek with its marks, Hebrew, Arabic, Chinese, Japanese, Korean, signs and emoji.
static fz_font* spareFor(fz_context* x, int script, int, int, int, int) {
    const char* n = script == UCDN_SCRIPT_HEBREW ? "NotoSerifHebrew-Regular.otf" : script == UCDN_SCRIPT_ARABIC ? "NotoNaskhArabic-Regular.otf" : script == UCDN_SCRIPT_THAI ? "NotoSerifThai-Regular.otf" : script == UCDN_SCRIPT_DEVANAGARI ? "NotoSerifDevanagari-Regular.otf"
        : script == UCDN_SCRIPT_HAN || script == UCDN_SCRIPT_HIRAGANA || script == UCDN_SCRIPT_KATAKANA || script == UCDN_SCRIPT_BOPOMOFO || script == UCDN_SCRIPT_HANGUL ? "DroidSansFallback.ttf" : script <= UCDN_SCRIPT_CYRILLIC ? "NotoSerif-Regular.otf" : nullptr;
    Asset a = n ? asset(n) : Asset{nullptr, 0}; return a.size ? fz_new_font_from_memory(x, n, a.data, int(a.size), 0, 0) : nullptr;
}
// The engine asks for these when it finds a sign or an emoji (see mupdf.patch).
extern "C" const unsigned char* leer_sign(int which, int* len) { static const char* n[] = {"NotoSansSymbols-Regular.otf", "NotoSansSymbols2-Regular.otf", "NotoEmoji-Regular.ttf"}; Asset a = asset(n[which]); *len = int(a.size); return a.data; }
// ---- Breaking words at the end of the line, as Liang does it. The engine is told where each word may be broken (see mupdf.patch).
static std::map<string, std::map<string, vector<uint8_t>>> books_; static const std::map<string, vector<uint8_t>>* parts = nullptr; static size_t longest = 0;
static void hyphens(const string& lang) {
    parts = nullptr; if (!books_.count(lang)) { Asset a = asset(lang + ".pat"); if (!a.size) return; auto& m = books_[lang]; string w; vector<uint8_t> v{0}; for (size_t i = 0; i <= a.size; i++) { char c = i < a.size ? char(a.data[i]) : '\n'; if (c == '\n' || c == ' ' || c == '\r') { if (!w.empty()) m[w] = v; w.clear(); v = {0}; } else if (c >= '0' && c <= '9') v.back() = uint8_t(c - '0'); else { w += c; v.push_back(0); } } }
    parts = &books_[lang]; longest = 0; for (auto& e : *parts) longest = std::max(longest, e.first.size());
}
extern "C" float leer_letters, leer_words;
extern "C" int (*leer_hyphens)(const char*, const char*, int*, int);
static int breaks(const char* a, const char* b, int* at, int most) {
    if (!parts || b - a < 5 || b - a > 90) return 0; string w = "."; vector<size_t> from; auto letter = [](uint32_t c) { return (c >= 'a' && c <= 'z') || c >= 0xE0; }; string low; for (auto c : runes(string(a, b))) { if (c >= 'A' && c <= 'Z') c += 32; else if (c >= 0xC0 && c <= 0xDE && c != 0xD7) c += 32; low += utf8(c); } if (low.size() != size_t(b - a)) return 0;
    // Only the letters: what goes before and after the word is left whole.
    auto r = runes(low); size_t i0 = 0, i1 = r.size(); while (i0 < i1 && !letter(r[i0])) i0++; while (i1 > i0 && !letter(r[i1 - 1])) i1--; if (i1 - i0 < 5) return 0; size_t off = 0; for (size_t i = 0; i < i0; i++) off += utf8(r[i]).size(); for (size_t i = i0; i < i1; i++) { if (!letter(r[i])) return 0; from.push_back(off); string u = utf8(r[i]); w += u; off += u.size(); } from.push_back(off); w += "."; size_t lead = from[0];
    vector<uint8_t> v(w.size() + 1, 0); for (size_t i = 0; i < w.size(); i++) for (size_t n = 1; n <= longest && i + n <= w.size(); n++) { auto k = parts->find(w.substr(i, n)); if (k != parts->end()) for (size_t j = 0; j <= n; j++) v[i + j] = std::max(v[i + j], k->second[j]); }
    int n = 0; for (size_t i = 2; i + 3 < from.size() && n < most; i++) if (v[from[i] - lead + 1] & 1) at[n++] = int(from[i]); return n;
}
Doc::~Doc() { if (doc) fz_drop_document(fz(), doc); }
static string dirOf(const string& p) { size_t i = p.rfind('/'); return i == string::npos ? "" : p.substr(0, i + 1); }
static string clean(string p) { string o; for (size_t i = 0; i < p.size(); i++) if (p[i] == '%' && i + 2 < p.size()) { o += char(strtol(p.substr(i + 1, 2).c_str(), 0, 16)); i += 2; } else o += p[i]; vector<string> out; for (auto& s : split(o, '/')) if (s == "..") { if (!out.empty()) out.pop_back(); } else if (s != "." && !s.empty()) out.push_back(s); return join(out, "/"); }
static string att(const string& tag, const char* name) { std::smatch m; std::regex r(string("\\s") + name + "\\s*=\\s*(\"([^\"]*)\"|'([^']*)')"); return std::regex_search(tag, m, r) ? (m[2].matched ? m[2].str() : m[3].str()) : ""; }
void Doc::readSpine(fz_context* x, fz_archive* z) {
    auto entry = [&](const string& n) { string o; fz_buffer* b = nullptr; fz_var(b); fz_try(x) { b = fz_read_archive_entry(x, z, n.c_str()); unsigned char* d; size_t k = fz_buffer_storage(x, b, &d); o.assign((char*)d, k); } fz_always(x) fz_drop_buffer(x, b); fz_catch(x) o.clear(); return o; };
    string box = entry("META-INF/container.xml"); std::smatch m; string opf; std::regex root("<[\\w:]*rootfile\\s[^>]*>"); if (std::regex_search(box, m, root)) opf = clean(att(m[0], "full-path")); string t = entry(opf), dir = dirOf(opf); std::map<string, string> items; std::regex lang("<[\\w]*:?language[^>]*>\\s*([a-zA-Z]{2})"); if (std::regex_search(t, m, lang)) language = fold(m[1]);
    std::regex item("<[\\w:]*item\\s[^>]*>"), ref("<[\\w:]*itemref\\s[^>]*>"); for (std::sregex_iterator i(t.begin(), t.end(), item), e; i != e; ++i) { string g = i->str(), h = clean(dir + plain(att(g, "href"))); items[att(g, "id")] = h; if ((" " + att(g, "properties") + " ").find(" nav ") != string::npos) { navText = entry(h); navDir = dirOf(h); } }
    for (std::sregex_iterator i(t.begin(), t.end(), ref), e; i != e; ++i) { auto k = items.find(att(i->str(), "idref")); if (k == items.end()) continue; hrefs.push_back(k->second); weight.push_back(std::max(1.0, std::ceil(double(entry(k->second).size()) / 1024))); }
}
bool Doc::open(const string& p, bool isPdf, const string& key) {
    if (doc) { fz_drop_document(fz(), doc); doc = nullptr; } locked = false; problem.clear(); pass = key; path = p; pdf = isPdf; fz_context* x = fz(); static bool once = (fz_install_load_system_font_funcs(x, fontFor, nullptr, spareFor), true); (void)once; fz_archive* z = nullptr; fz_var(z);
    fz_try(x) { doc = fz_open_document(x, p.c_str()); if (fz_needs_password(x, doc) && !(pdf && !key.empty() && fz_authenticate_password(x, doc, key.c_str()))) { locked = pdf; fz_throw(x, FZ_ERROR_ARGUMENT, "protegido"); } if (!pdf) { z = fz_open_zip_archive(x, p.c_str()); readSpine(x, z); } }
    fz_always(x) fz_drop_archive(x, z); fz_catch(x) { problem = fz_caught_message(x); return false; } return true;
}
void Doc::lay(const Look& l, int W, int H) {
    look = l; w = W; h = H; cache.clear(); fits.clear(); tallness.clear(); counted.clear(); if (pdf) { look.cols = l.wide ? 1 : l.cols; tocDone = false; return; } look.wide = false; W /= across(); leer_letters = float(l.letters); leer_words = float(l.words); fz_context* x = fz(); char b[700];
    // The page is laid out with letters of 16, as the books expect, and drawn larger: that way what they give in px, pt or rem is seen at its size too, and nothing is wider than the page.
    scale = pt(18) * l.size / 16; snprintf(b, sizeof b, "@page{margin:0 !important}html{margin:0 !important;padding:0 !important}body{margin:0 %.1fpx !important;padding:0 !important}", pt(26) * l.margins / scale); string css = string(b) + "img,svg{max-width:100%}p,div,section,article{width:auto !important}";
    // What the reader has chosen goes before what the book says of itself; what they have not touched is left to the book.
    if (!l.font.empty()) css += "body,p,div,span,li,blockquote,a,em,i,b,strong{font-family:" + l.font + " !important}h1,h2,h3,h4{font-family:Literata}"; if (l.bold) css += "body,p,div,span,li{font-weight:bold !important}";
    if (l.align) css += l.align == 1 ? "p,li{text-align:left !important}" : "p,li{text-align:justify !important}"; if (l.spacing > 0) { snprintf(b, sizeof b, "body,p,div,li{line-height:%.2f !important}", l.spacing); css += b; } if (l.paragraphs > 0) { snprintf(b, sizeof b, "p{margin-bottom:%.2fem !important}", l.paragraphs); css += b; }
    fz_empty_store(x); // pages laid out before are kept there with the old style
    hyphens(l.align == 1 || !l.hyphens ? "" : language); leer_hyphens = breaks;
    fz_try(x) { fz_set_user_css(x, css.c_str()); fz_layout_document(x, doc, float(W / scale), float(H / scale), 16); } fz_catch(x) problem = fz_caught_message(x); tocDone = false;
}
int Doc::chapters() { int n = 0; fz_context* x = fz(); fz_try(x) n = fz_count_chapters(x, doc); fz_catch(x) n = 0; return n; }
int Doc::pages(int c) {
    if (auto i = counted.find(c); i != counted.end()) return i->second; int n = 0; fz_context* x = fz(); fz_try(x) n = fz_count_chapter_pages(x, doc, c); fz_catch(x) n = 0; if (pdf) return n;
    // What the book leaves after its last words may take a page of its own, with nothing on it.
    for (bool some = false; n > 1; n--) {
        fz_page* p = nullptr; fz_stext_page* t = nullptr; fz_var(p); fz_var(t); fz_stext_options o{}; o.flags = FZ_STEXT_PRESERVE_IMAGES;
        fz_try(x) { p = fz_load_chapter_page(x, doc, c, n - 1); t = fz_new_stext_page_from_page(x, p, &o); for (auto* k = t->first_block; k && !some; k = k->next) { if (k->type != FZ_STEXT_BLOCK_TEXT) some = true; else for (auto* l = k->u.t.first_line; l; l = l->next) for (auto* r = l->first_char; r; r = r->next) if (r->c > 32 && r->c != 0xA0) some = true; } }
        fz_always(x) { fz_drop_stext_page(x, t); fz_drop_page(x, p); } fz_catch(x) some = true;
        if (some) break;
    }
    return counted[c] = n;
}
Spot Doc::last() { int c = std::max(0, chapters() - 1); while (c > 0 && pages(c) < 1) c--; return {c, std::max(0, pages(c) - 1)}; }
int Doc::parts(Spot s) {
    if (!pdf || !look.wide) return 1; auto i = tallness.find(s.page); if (i == tallness.end()) { fz_context* x = fz(); fz_page* p = nullptr; fz_var(p); int n = h + head; fz_try(x) { p = fz_load_chapter_page(x, doc, 0, s.page); fz_rect r = area(p); n = int(double(r.y1 - r.y0) * w / (r.x1 - r.x0)); } fz_always(x) fz_drop_page(x, p); fz_catch(x) {} i = tallness.emplace(s.page, n).first; }
    int see = h + head, step = see - see / 12; return i->second <= see * 21 / 20 ? 1 : 1 + (i->second - see + step - 1) / step;
}
bool Doc::next(Spot& s, int by) { if (pdf && look.wide) { Spot n = s; n.part += by; if (n.part >= 0 && n.part < parts(s)) { s = n; return true; } n = {0, s.page + (by > 0 ? 1 : -1), 0}; if (n.page < 0 || n.page >= pages(0)) return false; if (by < 0) n.part = parts(n) - 1; s = n; return true; } Spot n = even(s); n.page += by * across(); if (by > 0) { while (n.page >= pages(n.ch)) { if (n.ch + 1 >= chapters()) return false; n = {n.ch + 1, 0}; } } else while (n.page < 0) { if (!n.ch) return false; n.ch--; n.page = pages(n.ch) - 1; } n = even(n); s = n; return true; }
fz_rect Doc::area(fz_page* p) {
    fz_context* x = fz(); fz_rect r = fz_bound_page(x, p); if (!pdf || !look.trim) return r; fz_device* d = nullptr; fz_rect t = fz_empty_rect; fz_var(d); fz_try(x) { d = fz_new_bbox_device(x, &t); fz_run_page(x, p, d, fz_identity, nullptr); fz_close_device(x, d); } fz_always(x) fz_drop_device(x, d); fz_catch(x) {} t = fz_intersect_rect(fz_expand_rect(t, 6), r); return !fz_is_empty_rect(t) && t.x1 - t.x0 > (r.x1 - r.x0) / 4 ? t : r;
}
fz_matrix Doc::fit(fz_page* p, Spot s) {
    auto i = fits.find(s); if (i != fits.end()) return i->second; int cw = w / across(), left = (s.page % across()) * cw; if (!pdf) { fz_rect r = fz_bound_page(fz(), p); return fits[s] = fz_concat(fz_concat(fz_translate(-r.x0, -r.y0), fz_scale(float(scale), float(scale))), fz_translate(float(left), float(head))); } fz_rect r = area(p); int see = h + head;
    if (look.wide) { float k = float(w) / (r.x1 - r.x0); int tall = int((r.y1 - r.y0) * k), n = parts(s), step = see - see / 12, y = n < 2 ? (see - tall) / 2 : -std::min(s.part * step, tall - see); return fits[s] = fz_concat(fz_concat(fz_translate(-r.x0, -r.y0), fz_scale(k, k)), fz_translate(0, float(y))); }
    float k = std::min(cw / (r.x1 - r.x0), see / (r.y1 - r.y0)); return fits[s] = fz_concat(fz_concat(fz_translate(-r.x0, -r.y0), fz_scale(k, k)), fz_translate(left + (cw - (r.x1 - r.x0) * k) / 2, (see - (r.y1 - r.y0) * k) / 2));
}
// Some letters are too light for this screen, or were meant for a dark ground that the engine does not draw: those that would not be read are drawn black, or white.
static void (*fillText)(fz_context*, fz_device*, const fz_text*, fz_matrix, fz_colorspace*, const float*, float, fz_color_params) = nullptr; static Canvas* under = nullptr; static fz_matrix placed;
static void clearText(fz_context* x, fz_device* d, const fz_text* t, fz_matrix m, fz_colorspace* cs, const float* color, float alpha, fz_color_params q) {
    float g = 0; if (cs) fz_convert_color(x, cs, color, fz_device_gray(x), &g, nullptr, q); fz_rect r = fz_bound_text(x, t, nullptr, fz_concat(m, placed)); vector<float> k; for (int i = 0; i < 5; i++) { int px = int(r.x0 + (r.x1 - r.x0) * float(i) / 4), py = int((r.y0 + r.y1) / 2); k.push_back(under && px >= 0 && py >= 0 && px < under->w && py < under->h ? under->px[size_t(py) * under->w + px] / 255.f : 1); } std::sort(k.begin(), k.end()); float ground = k[2]; /* the middle one: it may touch a picture */ if (std::abs(g - ground) < .5) g = ground > .5 ? 0 : 1; fillText(x, d, t, m, fz_device_gray(x), &g, alpha, q);
}
bool Doc::draw(Spot s, Canvas& c) {
    fz_context* x = fz(); bool ok = true; memset(c.px.data(), 255, c.px.size()); s = even(s); int n = pages(s.ch);
    for (int i = 0; i < across() && s.page + i < n; i++) { Spot o = s; o.page += i; fz_page* p = nullptr; fz_pixmap* m = nullptr; fz_device* d = nullptr; fz_var(p); fz_var(m); fz_var(d);
        fz_try(x) { p = fz_load_chapter_page(x, doc, o.ch, o.page); fz_matrix t = fit(p, o); m = fz_new_pixmap_with_data(x, fz_device_gray(x), c.w, c.h, nullptr, 0, c.w, c.px.data()); d = fz_new_draw_device(x, t, m); if (!pdf) { fillText = d->fill_text; under = &c; placed = t; d->fill_text = clearText; } fz_run_page(x, p, d, fz_identity, nullptr); fz_close_device(x, d); }
        fz_always(x) { fz_drop_device(x, d); fz_drop_pixmap(x, m); fz_drop_page(x, p); } fz_catch(x) { problem = fz_caught_message(x); ok = false; } }
    if (pdf) c.fill({0, h + head, c.w, c.h - h - head}, 255); // what goes on in the next part, under the number of the page
    return ok;
}
string Letters::text(int a, int b) const { string o; a = std::max(0, a); for (int i = a; i < b && i < int(c.size()); i++) { if (i > a && line[i] != line[i - 1] && !o.empty() && o.back() != ' ' && o.back() != '-' && c[i - 1] != 0xAD) o += ' '; if (c[i] != 0xAD) o += utf8(c[i]); } return o; }
/// Tells the hyphens that only break a word at the end of a line from those that are its own, which the file has written.
void Doc::soften(Letters& l, int ch) {
    int n = int(l.c.size()); auto word = [](uint32_t c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c >= 0xC0; }; for (int i = 1; i < n; i++) { if ((l.c[i] != '-' && l.c[i] != 0x2010) || (i + 1 < n && l.line[i + 1] == l.line[i]) || !word(l.c[i - 1])) continue; if (pdf) { if (i + 1 < n && word(l.c[i + 1]) && !(l.c[i + 1] >= 'A' && l.c[i + 1] <= 'Z')) l.c[i] = 0xAD; continue; }
        if (sourceOf != ch) { sourceOf = ch; source.clear(); if (ch < int(hrefs.size())) { fz_context* x = fz(); fz_archive* z = nullptr; fz_buffer* b = nullptr; fz_var(z); fz_var(b); fz_try(x) { z = fz_open_zip_archive(x, path.c_str()); b = fz_read_archive_entry(x, z, hrefs[size_t(ch)].c_str()); unsigned char* d; size_t k = fz_buffer_storage(x, b, &d); source.assign((char*)d, k); } fz_always(x) { fz_drop_buffer(x, b); fz_drop_archive(x, z); } fz_catch(x) source.clear(); } }
        string w = utf8(l.c[i]); for (int k = i - 1; k >= 0 && k > i - 9 && word(l.c[k]) && l.line[k] == l.line[i]; k--) w = utf8(l.c[k]) + w; for (int k = i + 1; k < n && k < i + 9 && word(l.c[k]) && l.line[k] == l.line[i + 1]; k++) w += utf8(l.c[k]); if (source.find(w) == string::npos) l.c[i] = 0xAD; }
}
const Letters& Doc::letters(Spot s) {
    s = even(s); auto i = cache.find(s); if (i != cache.end()) return i->second; if (cache.size() > 12) for (auto k = cache.begin(); k != cache.end();) if (k->first.ch != s.ch || std::abs(k->first.page - s.page) > 2 * across()) k = cache.erase(k); else ++k; /* the pages next to it stay: somebody may be looking at them */ Letters l; fz_context* x = fz(); int n = 0, all = pages(s.ch), wy = h + head;
    for (int k = 0; k < across() && s.page + k < all; k++) { Spot o = s; o.page += k; fz_page* p = nullptr; fz_stext_page* t = nullptr; fz_var(p); fz_var(t);
    fz_try(x) { p = fz_load_chapter_page(x, doc, o.ch, o.page); fz_matrix m = fit(p, o); t = fz_new_stext_page_from_page(x, p, nullptr); for (auto* b = t->first_block; b; b = b->next) if (b->type == FZ_STEXT_BLOCK_TEXT) for (auto* k = b->u.t.first_line; k; k = k->next, n++) for (auto* c = k->first_char; c; c = c->next) { fz_rect r = fz_transform_rect(fz_rect_from_quad(c->quad), m); if (look.wide && (r.y1 < 0 || r.y0 > wy)) continue; l.c.push_back(c->c == 0xA0 ? ' ' : c->c); l.line.push_back(n); l.at.push_back({int(r.x0), int(r.y0), std::max(1, int(r.x1 - r.x0 + .5)), int(r.y1 - r.y0)}); } }
    fz_always(x) { fz_drop_stext_page(x, t); fz_drop_page(x, p); } fz_catch(x) problem = fz_caught_message(x); } soften(l, s.ch); return cache[s] = l;
}
double Doc::within(Spot s) { int n = pages(s.ch); return n > 0 ? double(s.page) / n : 0; }
double Doc::whole(Spot s) { if (pdf) { int n = pages(0); return n > 1 ? double(s.page) / (n - 1) : 1; } double all = 0, b = 0; for (size_t i = 0; i < weight.size(); i++) { if (int(i) < s.ch) b += weight[i]; all += weight[i]; } return all > 0 && s.ch < int(weight.size()) ? (b + (s.page ? within(s) : 0) * weight[s.ch]) / all : 0; }
Spot Doc::at(double p) { p = std::min(1.0, std::max(0.0, p)); if (pdf) return even({0, int(p * std::max(0, pages(0) - 1) + .5)}); double all = 0; for (auto v : weight) all += v; double g = p * all; for (size_t i = 0; i < weight.size(); i++) { if (g < weight[i] || i + 1 == weight.size()) { int n = pages(int(i)); return even({int(i), std::max(0, std::min(n - 1, int(g / weight[i] * n + 1e-6)))}); } g -= weight[i]; } return {}; }
string Doc::locate(Spot s, const string& t, const string& b, const string& a, double part) {
    if (pdf) return std::to_string(s.page + 1); double all = 0, w = within(s) + part * across() / std::max(1, pages(s.ch)); for (auto v : weight) all += v; json j = {{"href", s.ch < int(hrefs.size()) ? hrefs[s.ch] : ""}, {"type", "application/xhtml+xml"}, {"locations", {{"progression", w}, {"totalProgression", whole(s) + (all > 0 && s.ch < int(weight.size()) ? (w - (s.page ? within(s) : 0)) * weight[size_t(s.ch)] / all : 0)}}}}; string n = chapter(s); if (!n.empty()) j["title"] = n; if (!t.empty()) j["text"] = {{"before", b}, {"highlight", t}, {"after", a}}; return j.dump(-1, ' ', false, json::error_handler_t::replace);
}
int Doc::hrefAt(const string& h) { string k = clean(h.substr(0, h.find('#'))); for (size_t i = 0; i < hrefs.size(); i++) if (hrefs[i] == k) return int(i); for (size_t i = 0; i < hrefs.size(); i++) if (hrefs[i].size() > k.size() ? hrefs[i].compare(hrefs[i].size() - k.size(), k.size(), k) == 0 : k.compare(k.size() - hrefs[i].size(), hrefs[i].size(), hrefs[i]) == 0) return int(i); return -1; }
std::optional<Spot> Doc::find(const string& l, double p, const string& text) {
    if (pdf) { int n = atoi(l.c_str()); if (!l.empty() && l[0] == '{') n = int(num(parse(l), "page")); if (n > 0) return even(Spot{0, std::min(n, pages(0)) - 1}); return p > 0 ? std::optional<Spot>(at(p)) : std::nullopt; }
    if (!l.empty() && l[0] == '{') { json j = parse(l); int c = hrefAt(str(j, "href")); if (c >= 0) { int n = pages(c); json k = of(j, "locations", json::object()); Spot s = even({c, std::max(0, std::min(n - 1, int(num(k, "progression") * n + 1e-6)))});
        // A highlight is where its words are, whatever the size of the letters says.
        json m = {{"location", l}, {"text", text.empty() ? str(of(j, "text", json::object()), "highlight") : text}}; if (!str(m, "text").empty()) for (int d = 0; d < 7; d++) for (int g : {1, -1}) { Spot o{c, s.page + g * d * across()}; if (o.page >= 0 && o.page < n && range(m, o)) return o; if (!d) break; } return s; } }
    int c = -1; if (l.rfind("epubcfi(/6/", 0) == 0) c = atoi(l.c_str() + 11) / 2 - 1; if (c >= 0 && c < chapters() && p <= 0) return Spot{c, 0}; if (p > 0) return at(p); return std::nullopt;
}
std::optional<std::pair<int, int>> Doc::range(const json& m, Spot s) {
    string l = str(m, "location"); json j = !l.empty() && l[0] == '{' ? parse(l) : json(); if (pdf) { if (int(num(j, "page")) != s.page + 1) return std::nullopt; } else { if (!j.is_object() || hrefAt(str(j, "href")) != s.ch) return std::nullopt; } auto& t = letters(s); vector<uint32_t> hay; vector<int> back; for (size_t i = 0; i < t.c.size(); i++) if (t.c[i] > 32 && t.c[i] != '-' && t.c[i] != 0xAD) { hay.push_back(t.c[i]); back.push_back(int(i)); }
    auto key = [](const string& s) { vector<uint32_t> o; for (auto r : runes(s)) if (r > 32 && r != 0xA0 && r != '-' && r != 0xAD) o.push_back(r); return o; }; auto w = key(str(m, "text")); if (w.empty() || hay.empty()) return std::nullopt; auto before = key(str(of(j, "text", json::object()), "before")); 
    // What is before it, as far as it goes back: the page before has the rest.
    vector<uint32_t> lead; if (!pdf && s.page > 0 && before.size()) { Spot o = s; if (next(o, -1) && o.ch == s.ch) for (auto c : letters(o).c) if (c > 32 && c != '-' && c != 0xAD) lead.push_back(c); }
    int best = -1, score = -1; for (auto i = hay.begin(); (i = std::search(i, hay.end(), w.begin(), w.end())) != hay.end(); ++i) { int k = int(i - hay.begin()), n = 0; auto prior = [&](int d) -> uint32_t { return d <= k ? hay[size_t(k - d)] : size_t(d - k) <= lead.size() ? lead[lead.size() - size_t(d - k)] : 0; }; while (n < int(before.size()) && prior(n + 1) == before[before.size() - 1 - size_t(n)]) n++; if (n > score) { score = n; best = k; } }
    // The same word is on many pages: it is this one if what goes before is the same or, when that is not known, if it was said to be about here.
    if (best >= 0 && !pdf && w.size() < 40 && (before.empty() || score < std::min(12, int(before.size())))) { double p = num(of(j, "locations", json::object()), "progression", -1); if (std::abs(p - within(s)) * pages(s.ch) > across() + .01) best = -1; }
    if (best >= 0) return std::make_pair(back[best], back[best + w.size() - 1] + 1);
    // One that begins on the page before or goes on in the next, where the rest of it has to be.
    auto rest = [&](int by, size_t a, size_t b) { if (look.wide) return true; Spot o = s; if (!next(o, by) || o.ch != s.ch) return false; vector<uint32_t> k; for (auto c : letters(o).c) if (c > 32 && c != '-' && c != 0xAD) k.push_back(c); size_t n = std::min(b - a, k.size()); return by > 0 ? std::equal(k.begin(), k.begin() + long(n), w.begin() + long(a)) : std::equal(k.end() - long(n), k.end(), w.begin() + long(b - n)); };
    for (size_t n = std::min(w.size() - 1, hay.size()); n >= 4; n--) { if (std::equal(w.begin(), w.begin() + long(n), hay.end() - long(n)) && rest(1, n, w.size())) return std::make_pair(back[hay.size() - n], back.back() + 1); if (std::equal(w.end() - long(n), w.end(), hay.begin()) && rest(-1, 0, w.size() - n)) return std::make_pair(back[0], back[n - 1] + 1); } return std::nullopt;
}
// Knowing the page of a place inside a chapter means laying the chapter out, so it waits until somebody asks: the whole book takes many seconds on the device.
void Doc::settle(Entry& e) { if (!e.loose) return; e.loose = false; fz_context* x = fz(); fz_try(x) { float a, b; fz_location l = fz_resolve_link(x, doc, e.uri.c_str(), &a, &b); if (l.chapter == e.at.ch && l.page > 0) e.at.page = l.page; } fz_catch(x) {} }
Spot Doc::place(int i) { contents(); if (i < 0 || i >= int(toc.size())) return {}; settle(toc[size_t(i)]); return even(toc[size_t(i)].at); }
static void walk(fz_context* x, fz_document* d, fz_outline* o, int lv, vector<Entry>& out, const function<int(const string&)>& file) { for (; o; o = o->next) { Entry e{trim(o->title ? o->title : ""), lv, {}, o->uri ? o->uri : ""}; int c = o->uri && file ? file(e.uri) : -1; if (c >= 0) { e.at = {c, 0}; e.loose = e.uri.find('#') != string::npos; } else if (o->uri) { fz_try(x) { float a, b; fz_location l = fz_resolve_link(x, d, o->uri, &a, &b); e.at = {std::max(0, l.chapter), std::max(0, l.page)}; } fz_catch(x) {} } if (!e.title.empty()) out.push_back(e); walk(x, d, o->down, lv + 1, out, file); } }
const vector<Entry>& Doc::contents() { if (tocDone) return toc; tocDone = true; toc.clear(); fz_context* x = fz(); fz_outline* o = nullptr; fz_var(o); fz_try(x) { o = fz_load_outline(x, doc); walk(x, doc, o, 0, toc, pdf ? function<int(const string&)>() : [this](const string& h) { return hrefAt(h); }); } fz_always(x) fz_drop_outline(x, o); fz_catch(x) {}
    // The newer books bring theirs as one more page, which the engine does not read.
    if (toc.empty() && !navText.empty()) {
        size_t a = 0, b = string::npos; std::regex nav("<nav\\b[^>]*>"); for (std::sregex_iterator i(navText.begin(), navText.end(), nav), e; i != e; ++i) if (i->str().find("toc") != string::npos) { a = size_t(i->position()); b = navText.find("</nav>", a); break; }
        string t = navText.substr(a, b == string::npos ? b : b - a); int lv = -1; for (size_t i = 0; i < t.size(); i++) { if (t[i] != '<') continue; if (!t.compare(i, 3, "<ol")) lv++; else if (!t.compare(i, 4, "</ol")) lv--; else if (!t.compare(i, 3, "<a ")) { size_t g = t.find('>', i), z = t.find("</a>", i); if (g == string::npos || z == string::npos) break; string h = plain(att(t.substr(i, g - i + 1), "href")), frag = h.find('#') == string::npos ? "" : h.substr(h.find('#')); string file = clean(navDir + h.substr(0, h.find('#'))); int c = hrefAt(file); Entry en{plain(t.substr(g + 1, z - g - 1)), std::max(0, lv), {c, 0}, file + frag}; if (c >= 0 && !en.title.empty()) { en.loose = !frag.empty(); toc.push_back(en); } i = z; } }
    } return toc; }
string Doc::chapter(Spot s) { string n; Spot b{-1, 0}; contents(); for (auto& e : toc) if (e.at.ch == s.ch) settle(e); s.page += across() - 1; for (auto& e : toc) if (!(s < e.at) && !(e.at < b)) { n = e.title; b = e.at; } return n; }
bool Doc::link(Spot s, int px, int py, string& out, Spot& to) {
    s = even(s); if (across() > 1 && px >= w / across()) { s.page++; if (s.page >= pages(s.ch)) return false; }
    fz_context* x = fz(); fz_page* p = nullptr; fz_link* l = nullptr; bool ok = false; fz_var(p); fz_var(l); int near = pt(9);
    fz_try(x) { p = fz_load_chapter_page(x, doc, s.ch, s.page); fz_matrix m = fit(p, s); l = fz_load_links(x, p); for (auto* k = l; k && !ok; k = k->next) { fz_rect r = fz_transform_rect(k->rect, m); if (px >= r.x0 - near && px <= r.x1 + near && py >= r.y0 - near && py <= r.y1 + near) { out = k->uri; if (!fz_is_external_link(x, k->uri)) { float a, b; fz_location q = fz_resolve_link(x, doc, k->uri, &a, &b); to = even({q.chapter, q.page}); } else to = {-1, 0}; ok = true; } } }
    fz_always(x) { fz_drop_link(x, l); fz_drop_page(x, p); } fz_catch(x) ok = false; return ok;
}
string Doc::note(const string& uri) {
    size_t h = uri.find('#'); if (h == string::npos || pdf) return ""; int c = hrefAt(uri.substr(0, h)); if (c < 0) return ""; string id = uri.substr(h + 1), t; fz_context* x = fz(); fz_archive* z = nullptr; fz_buffer* b = nullptr; fz_var(z); fz_var(b); fz_try(x) { z = fz_open_zip_archive(x, path.c_str()); b = fz_read_archive_entry(x, z, hrefs[c].c_str()); unsigned char* d; size_t n = fz_buffer_storage(x, b, &d); t.assign((char*)d, n); } fz_always(x) { fz_drop_buffer(x, b); fz_drop_archive(x, z); } fz_catch(x) return "";
    size_t p = t.find("id=\"" + id + "\""); if (p == string::npos) return ""; size_t a = t.rfind('<', p); if (a == string::npos) return ""; string tag; for (size_t i = a + 1; i < t.size() && isalnum((unsigned char)t[i]); i++) tag += t[i];
    // The mark may be a small one inside the paragraph that says it.
    if (tag == "a" || tag == "sup" || tag == "span") { for (auto k : {"<p", "<li", "<div", "<aside", "<td"}) { size_t q = t.rfind(k, a); if (q != string::npos && a - q < 400) { a = q; tag = string(k).substr(1); break; } } } size_t e = t.find("</" + tag + ">", a); if (e == string::npos || e - a > 6000) return ""; return plain(t.substr(a, e - a));
}
string Doc::words(Spot s) { auto& l = letters(s); return l.text(0, int(l.c.size())); }
std::optional<Hit> Doc::search(const string& what, Spot& from) {
    auto same = [](uint32_t c) -> uint32_t { return c == 0x2018 || c == 0x2019 ? '\'' : c == 0x201C || c == 0x201D ? '"' : c; }; auto w = runes(fold(what)); for (auto& c : w) c = same(c); if (w.empty()) return std::nullopt; auto& l = letters(from); vector<uint32_t> hay; vector<int> back; auto put = [&](uint32_t c, size_t i) { hay.push_back(c); back.push_back(int(i)); };
    // The words go on in the next line, whole ones and those broken by a hyphen.
    for (size_t i = 0; i < l.c.size(); i++) { if (i && l.line[i] != l.line[i - 1] && l.c[i - 1] != 0xAD && !hay.empty() && hay.back() != ' ' && hay.back() != '-') put(' ', i); if (l.c[i] != 0xAD) for (auto r : runes(fold(utf8(l.c[i])))) put(same(r), i); } auto i = std::search(hay.begin(), hay.end(), w.begin(), w.end()); if (i == hay.end()) return std::nullopt; int a = back[size_t(i - hay.begin())], b = back[size_t(i - hay.begin()) + w.size() - 1] + 1; auto cutOff = [&](int k) { return k > 0 && k < int(l.c.size()) && l.line[k] != l.line[k - 1] && l.c[k - 1] > 32 && l.c[k - 1] != '-' && l.c[k - 1] != 0xAD ? " " : ""; }; return Hit{from, l.text(a - 40, a) + cutOff(a), l.text(a, b), cutOff(b) + l.text(b, b + 60)};
}
std::optional<Pic> Doc::pictureAt(Spot s, int px, int py) {
    s = even(s); if (across() > 1 && px >= w / across()) { s.page++; if (s.page >= pages(s.ch)) return std::nullopt; }
    fz_context* x = fz(); fz_page* p = nullptr; fz_stext_page* t = nullptr; std::optional<Pic> out; fz_pixmap* m = nullptr; fz_device* d = nullptr; fz_var(p); fz_var(t); fz_var(m); fz_var(d); fz_stext_options o{}; o.flags = FZ_STEXT_PRESERVE_IMAGES;
    fz_try(x) { p = fz_load_chapter_page(x, doc, s.ch, s.page); fz_matrix k = fit(p, s); t = fz_new_stext_page_from_page(x, p, &o); for (auto* b = t->first_block; b; b = b->next) if (b->type == FZ_STEXT_BLOCK_IMAGE) { fz_rect r = fz_transform_rect(b->bbox, k); if (px < r.x0 || px > r.x1 || py < r.y0 || py > r.y1 || r.x1 - r.x0 < pt(60)) continue; auto* im = b->u.i.image; double z = std::min(double(plat->w) / im->w, double(plat->h) / im->h); int iw = std::max(1, int(im->w * z)), ih = std::max(1, int(im->h * z)); m = fz_new_pixmap(x, fz_device_gray(x), iw, ih, nullptr, 0); fz_clear_pixmap_with_value(x, m, 255); d = fz_new_draw_device(x, fz_identity, m); fz_fill_image(x, d, im, fz_scale(iw, ih), 1, fz_default_color_params); fz_close_device(x, d); Pic q; q.w = iw; q.h = ih; auto* sm = fz_pixmap_samples(x, m); q.px.assign(sm, sm + size_t(iw) * ih); out = q; break; } }
    fz_always(x) { fz_drop_device(x, d); fz_drop_pixmap(x, m); fz_drop_stext_page(x, t); fz_drop_page(x, p); } fz_catch(x) out.reset(); return out;
}
