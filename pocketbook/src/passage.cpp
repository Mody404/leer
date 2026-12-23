#include "passage.h"
#include "gfx.h"
#include <mupdf/fitz.h>
#include <algorithm>
typedef uint32_t R;
static bool letter(R c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= 0xC0 && c < 0x250 && c != 0xD7 && c != 0xF7) || c == 0xAA || c == 0xBA; }
static R low(R c) { if (c >= 'A' && c <= 'Z') return c + 32; if (c >= 0xC0 && c <= 0xDE && c != 0xD7) return c + 32; if (c >= 0x100 && c < 0x180 && c != 0x130 && c != 0x131 && c != 0x138 && c != 0x149 && c != 0x178) { bool odd = (c >= 0x139 && c <= 0x148) || c >= 0x179; return (c % 2 == (odd ? 1u : 0u)) ? c + 1 : c; } return c; }
static bool capital(R c) { return letter(c) && low(c) != c; }
static R bare(R c) { c = low(c); if (c < 0xC0) return c; auto f = runes(fold(utf8(c))); return f.empty() ? c : f[0]; }
static bool closes(R c) { return c == '.' || c == '!' || c == '?' || c == 0x2026 || c == ':'; }
static bool opens(R c) { return c == 0x2014 || c == 0x2013 || c == 0xAB || c == 0xBF || c == 0xA1 || c == 0x201C || c == 0x2018 || c == '"' || c == '(' || c == '['; }

struct Word { size_t a, b; bool first; string text; };
static const std::set<string>& skipped() { static const std::set<string> s = [] { std::set<string> o; for (auto& w : split("enero febrero marzo abril mayo junio julio agosto septiembre setiembre octubre noviembre diciembre lunes martes miercoles jueves viernes sabado domingo january february march april may june july august september october november december monday tuesday wednesday thursday friday saturday sunday janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre gennaio febbraio aprile maggio giugno luglio settembre ottobre dicembre janeiro fevereiro marco abril maio junho julho setembro outubro novembro dezembro capitulo chapter chapitre capitolo parte part prologo epilogo nota si no ya pero que", ' ')) o.insert(w); return o; }(); return s; }
static const std::set<string>& titles() { static const std::set<string> s = [] { std::set<string> o; for (auto& w : split("senor senora senorita sr sra srta don dona dr dra doctor doctora mr mrs ms miss mister sir lord lady madame monsieur mademoiselle signor signora senhor senhora senyor senyora tio tia padre madre papa mama abuelo abuela rey reina capitan coronel general inspector inspectora comisario usted ustedes vd ud", ' ')) o.insert(w); return o; }(); return s; }
/// The words that begin with a capital, those that go together joined, and whether each opens a sentence.
/// `small` counts those without a capital, the first time, and tells common words from names the second.
static vector<Word> capitals(const vector<R>& t, const std::map<string, int>* known, std::map<string, int>& small) {
    vector<Word> out; bool first = true; size_t i = 0, n = t.size();
    while (i < n) {
        R c = t[i]; if (c == '\n' || closes(c) || opens(c)) { if (c == '.') { size_t a = i; string w; while (a > 0 && i - a < 6 && letter(t[a - 1])) w = utf8(t[--a]) + w; if (i - a == 1 || (i - a > 1 && titles().count(fold(w)))) { i++; continue; } } first = true; i++; continue; } if (!letter(c)) { if (c >= '0' && c <= '9') first = false; i++; continue; }
        auto end = [&](size_t k) { while (k < n && (letter(t[k]) || ((t[k] == '\'' || t[k] == 0x2019 || t[k] == '-') && k + 1 < n && letter(t[k + 1])))) k++; return k; }; auto word = [&](size_t a, size_t b) { string o; for (; a < b; a++) o += utf8(t[a]); return o; }; size_t e = end(i); bool shout = e - i > 1; for (size_t k = i; k < e && shout; k++) if (letter(t[k]) && !capital(t[k])) shout = false;
        if (!capital(c) || shout || e - i < 2) { if (!known && !capital(c)) small[word(i, e)]++; first = false; i = e; continue; }
        // One by one the first time; then with those that follow, to have whole names.
        if (!known) { out.push_back({i, e, first, word(i, e)}); first = false; i = e; continue; }
        vector<std::pair<size_t, size_t>> parts{{i, e}}; size_t k = e; while (parts.size() < 4 && k + 1 < n && t[k] == ' ') { size_t a = k + 1, b = end(a); if (a < n && capital(t[a]) && b - a > 1) { bool sh = true; for (size_t j = a; j < b; j++) if (!capital(t[j])) sh = false; if (sh) break; parts.push_back({a, b}); k = b; continue; } string w = word(a, b); if ((w == "de" || w == "del" || w == "la" || w == "van" || w == "von" || w == "of" || w == "di" || w == "da" || w == "du") && b + 1 < n && t[b] == ' ' && capital(t[b + 1])) { size_t b2 = end(b + 1); if (b2 - b < 3) break; parts.push_back({b + 1, b2}); k = b2; continue; } break; }
        size_t p = 0; auto common = [&](size_t a, size_t b) { string s; for (size_t k = a; k < b; k++) s += utf8(low(t[k])); auto x = small.find(s); auto m = known->find(word(a, b)); return x != small.end() && x->second > (m == known->end() ? 0 : m->second); }; auto good = [&](size_t q) { size_t a = parts[q].first, b = parts[q].second; string w = fold(word(a, b)); return !skipped().count(w) && !titles().count(w) && !(b - a < 4 && common(a, b)); }; while (p < parts.size()) { string w = word(parts[p].first, parts[p].second); auto m = known->find(w); if (!good(p) || (p == 0 && first && (m == known->end() || m->second < 2 || common(parts[0].first, parts[0].second)))) { p++; continue; } break; }
        if (p < parts.size()) { size_t q = parts.size(); while (q > p + 1 && !good(q - 1)) q--; if (q - p > 1 || !common(parts[p].first, parts[p].second)) out.push_back({parts[p].first, parts[q - 1].second, first && !p, word(parts[p].first, parts[q - 1].second)}); } first = false; i = k;
    }
    return out;
}
vector<Name> names(const vector<string>& chapters, const string& language) {
    if (language == "de") return {}; std::map<string, int> mid, count, small; vector<vector<R>> all; for (auto& c : chapters) all.push_back(runes(c)); for (auto& t : all) for (auto& w : capitals(t, nullptr, small)) if (!w.first) mid[w.text]++; for (auto& t : all) for (auto& w : capitals(t, &mid, small)) count[w.text]++;
    // "Ana" and "Ana Valdés" are one, unless there is more than one Ana.
    vector<string> big; for (auto& e : count) if (e.first.find(' ') != string::npos && e.second > 1) big.push_back(e.first); std::map<string, int> sum = count; for (auto& e : count) { auto in = [&](const string& l) { string a = " " + l + " ", b = " " + e.first + " "; return l != e.first && a.find(b) != string::npos; }; vector<string> of; for (auto& l : big) if (in(l)) of.push_back(l); vector<string> top; for (auto& l : of) { bool inside = false; for (auto& m : of) if (m != l && (" " + m + " ").find(" " + l + " ") != string::npos) inside = true; if (!inside) top.push_back(l); } if (top.size() == 1) { sum[top[0]] += e.second; sum.erase(e.first); } }
    vector<Name> o; for (auto& e : sum) if (e.second > 2) o.push_back({e.first, e.second}); std::sort(o.begin(), o.end(), [](const Name& a, const Name& b) { return a.times != b.times ? a.times > b.times : a.text < b.text; }); if (o.size() > 80) o.resize(80); return o;
}
static string piece(const vector<R>& t, size_t a, size_t b) { string o; for (; a < b && a < t.size(); a++) o += t[a] == '\n' ? " " : utf8(t[a]); return o; }
vector<Mention> mentions(const string& name, const vector<string>& chapters) {
    vector<R> w; for (R c : runes(trim(name))) w.push_back(bare(c)); vector<Mention> o; if (w.empty()) return o;
    for (size_t k = 0; k < chapters.size(); k++) { auto t = runes(chapters[k]); vector<R> f(t.size()); for (size_t i = 0; i < t.size(); i++) f[i] = t[i] == '\n' ? ' ' : bare(t[i]); for (auto i = f.begin(); (i = std::search(i, f.end(), w.begin(), w.end())) != f.end();) { size_t a = size_t(i - f.begin()), b = a + w.size(); if ((!a || !letter(t[a - 1])) && (b >= t.size() || !letter(t[b]))) o.push_back({piece(t, a > 80 ? a - 80 : 0, a), piece(t, a, b), piece(t, b, b + 80), int(k)}); i += long(w.size()); } }
    return o;
}
string lastRead(const vector<string>& chapters, size_t most) {
    string all; for (auto i = chapters.rbegin(); i != chapters.rend() && all.size() < most * 3; ++i) all = *i + "\n" + all; auto t = runes(all); while (!t.empty() && t.back() <= ' ') t.pop_back(); if (t.empty()) return ""; size_t from = t.size() > most ? t.size() - most : 0;
    // From the beginning of a sentence, or at least of a word.
    if (from) { size_t k = from; while (k < t.size() && !(t[k] == '\n' || ((t[k] == '.' || t[k] == '!' || t[k] == '?') && k + 1 < t.size() && t[k + 1] == ' '))) k++; if (k + 200 < t.size()) from = k + 1; else while (from < t.size() && t[from] != ' ') from++; } string o; for (size_t i = from; i < t.size(); i++) o += utf8(t[i]); vector<string> l; for (auto& p : split(o, '\n')) if (!trim(p).empty()) l.push_back(trim(p)); return join(l, "\n");
}
long placeOf(const string& text, const string& words, double about, bool end) {
    auto good = [](R c) { return letter(c) || (c >= '0' && c <= '9'); }; vector<R> hay, w; vector<size_t> back; size_t at = 0; for (R c : runes(text)) { size_t n = utf8(c).size(); if (good(c)) { hay.push_back(low(c)); back.push_back(at); } at += n; } for (R c : runes(words)) if (good(c)) w.push_back(low(c));
    if (w.empty() || hay.empty()) return -1; for (size_t n : {size_t(60), size_t(30), size_t(16)}) { if (w.size() < n && n > 16) continue; n = std::min(n, w.size()); auto a = end ? w.end() - long(n) : w.begin(); long best = -1; double far = 1e18, want = about * double(hay.size()); for (auto i = hay.begin(); (i = std::search(i, hay.end(), a, a + long(n))) != hay.end(); ++i) { long k = i - hay.begin(); double d = std::abs(double(k) - want); if (d < far) { far = d; best = k; } } if (best >= 0) return end ? long(back[size_t(best) + n - 1] + 1) : long(back[size_t(best)]); } return -1;
}
static string without(string t, const string& tag) { string o; size_t i = 0; for (;;) { size_t a = t.find("<" + tag, i); if (a == string::npos || (a + tag.size() + 1 < t.size() && isalpha((unsigned char)t[a + tag.size() + 1]))) { if (a == string::npos) { o += t.substr(i); break; } o += t.substr(i, a + 1 - i); i = a + 1; continue; } size_t b = t.find("</" + tag, a); o += t.substr(i, a - i); if (b == string::npos) break; b = t.find('>', b); if (b == string::npos) break; i = b + 1; } return o; }
vector<string> bookTexts(const string& path, const vector<string>& files) {
    vector<string> o; fz_context* x = fz(); fz_archive* z = nullptr; fz_var(z); fz_try(x) z = fz_open_zip_archive(x, path.c_str()); fz_catch(x) return o;
    for (auto& f : files) { string t; fz_buffer* b = nullptr; fz_var(b); fz_try(x) { b = fz_read_archive_entry(x, z, f.c_str()); unsigned char* d; size_t n = fz_buffer_storage(x, b, &d); t.assign((char*)d, n); } fz_always(x) fz_drop_buffer(x, b); fz_catch(x) t.clear(); for (auto k : {"head", "style", "script"}) t = without(t, k); o.push_back(plain(t)); } fz_drop_archive(x, z); return o;
}
vector<string> pdfTexts(const string& path, const string& pass, int last, function<bool(double)> step) {
    vector<string> o; fz_context* x = fz(); fz_document* d = nullptr; fz_var(d); fz_try(x) { d = fz_open_document(x, path.c_str()); if (fz_needs_password(x, d)) fz_authenticate_password(x, d, pass.c_str()); } fz_catch(x) { return o; }
    for (int i = 0; i <= last; i++) { string t; fz_stext_page* p = nullptr; fz_buffer* b = nullptr; fz_var(p); fz_var(b); fz_stext_options q{}; q.flags = FZ_STEXT_DEHYPHENATE; fz_try(x) { p = fz_new_stext_page_from_page_number(x, d, i, &q); bool fresh = true; for (auto* k = p->first_block; k; k = k->next) if (k->type == FZ_STEXT_BLOCK_TEXT) { if (!fresh) t += '\n'; fresh = false; for (auto* l = k->u.t.first_line; l; l = l->next) { for (auto* c = l->first_char; c; c = c->next) t += utf8(uint32_t(c->c)); if (!t.empty() && t.back() != ' ') t += ' '; } } } fz_always(x) { fz_drop_buffer(x, b); fz_drop_stext_page(x, p); } fz_catch(x) t.clear(); o.push_back(t); if (step && i % 10 == 0 && !step(double(i) / (last + 1))) break; } fz_drop_document(x, d); return o;
}
