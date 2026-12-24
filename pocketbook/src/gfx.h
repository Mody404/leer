#pragma once
#include "base.h"
struct Rect { int x = 0, y = 0, w = 0, h = 0; bool has(int px, int py) const { return px >= x && py >= y && px < x + w && py < y + h; } int r() const { return x + w; } int b() const { return y + h; } };
enum class Face { sans, medium, bold, title, titleBold, italic, mono };
struct Pic { int w = 0, h = 0; vector<uint8_t> px; };
/// The colours of the electronic paper of the app, for a screen of sixteen greys.
namespace Tone { const uint8_t page = 0xEE, surface = 0xFF, ink = 0x00, quiet = 0x44, soft = 0xDD, line = 0xBB, leaf = 0x22, onInk = 0xFF; }

struct Canvas {
    int w, h; vector<uint8_t> px; Rect clip;
    Canvas(int w, int h) : w(w), h(h), px(size_t(w) * h, 255), clip{0, 0, w, h} {}
    void fill(Rect r, uint8_t c);
    void round(Rect r, int radius, uint8_t c);
    void frame(Rect r, int radius, int line, uint8_t c);
    void dot(int x, int y, uint8_t c, int a);
    void mask(int x, int y, const Pic& m, uint8_t c);
    void picture(Rect r, const Pic& p, int radius);
    void darken(Rect r, uint8_t c); // as with a marker: what is black stays black
    void invert(Rect r);
};
int textWidth(const string& s, Face f, int size);
int ascent(Face f, int size);
/// Draws one line; `y` is where its box begins, a line and a third tall.
void drawText(Canvas& c, int x, int y, const string& s, Face f, int size, uint8_t ink);
vector<string> wrap(const string& s, Face f, int size, int width, int most);
const Pic& icon(const string& name, int size, double weight = 1.9);
/// What an SVG in black draws, to be put in any ink with `mask`.
Pic shape(const string& svg, int w, int h);
/// Any picture the book engine understands, in greys and no larger than asked.
std::optional<Pic> decode(const string& data, int w, int h, bool fill);
struct fz_context;
/// One for each thread.
fz_context* fz();
