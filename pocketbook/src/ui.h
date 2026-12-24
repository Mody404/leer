#pragma once
#include "gfx.h"
#include "plat.h"
/// Points, as in the app for the phone, to dots of this screen.
extern double unit; inline int pt(double v) { return int(v * unit + .5); }
struct Style { Face face; double size; uint8_t ink; };
namespace Type { const Style largeTitle{Face::titleBold, 31, Tone::ink}, title{Face::title, 22, Tone::ink}, title3{Face::title, 20, Tone::ink}, head{Face::bold, 17, Tone::ink}, body{Face::sans, 17, Tone::ink}, callout{Face::medium, 16, Tone::ink}, strong{Face::bold, 16, Tone::ink}, sub{Face::sans, 15, Tone::quiet}, subStrong{Face::bold, 15, Tone::ink}, foot{Face::sans, 13.5, Tone::quiet}, footStrong{Face::bold, 13.5, Tone::ink}, caption{Face::sans, 12.5, Tone::quiet}, tab{Face::medium, 11.5, Tone::ink}; }
typedef function<void()> Act;

/// Draws from top to bottom and remembers what is touched where. The same code measures first and draws later.
struct Ui {
    struct Zone { Rect r; Act tap, hold; };
    Canvas& c; int x, y, w; vector<Zone> zones; bool dry = false; bool onSurface = false; int firstRow = -1, lastRow = -1;   // where the rows of a card begin and end: they bring their own air
    int pen = -1;                                       // the foot of what is being written, so that the keyboard does not cover it
    /// What is outside is neither drawn nor touched.
    Rect view;
    Ui(Canvas& c, Rect r) : c(c), x(r.x), y(r.y), w(r.w), view(r) {}
    bool seen(const Rect& r) const { return !dry && r.b() > view.y && r.y < view.b(); }
    void gap(double p) { y += pt(p); }
    void zone(Rect r, Act tap, Act hold = nullptr);
    int height(const function<void()>& f);
    /// Text in the current column. Returns its width.
    int text(const string& s, Style st, int most = 0, int align = 0);
    void textAt(int x, int y, const string& s, Style st);
    void card(const function<void()>& f, double pad = 16);
    void inset(int left, int right, const function<void()>& f);
    /// Side by side, as tall as the tallest.
    void columns(const vector<int>& widths, int gap, const vector<function<void()>>& parts, int align = 0);
    void heading(const string& s, Act more = nullptr);
    enum Kind { main, second, quiet };
    void button(const string& s, const string& icon, Kind k, Act tap, bool on = true);
    void buttonAt(Rect r, const string& s, const string& icon, Kind k, Act tap, bool on = true);
    void iconAt(Rect r, const string& icon, Act tap, bool on = true, bool framed = false);
    /// `value` empty shows the hint.
    void field(const string& value, const string& hint, Act tap, const string& icon = "", Act clear = nullptr, bool secret = false, bool active = false);
    void segmented(const vector<string>& names, int at, function<void(int)> pick);
    void toggle(const string& s, bool on, Act tap, const string& under = "");
    void row(const string& icon, const string& s, const string& under, Act tap, const string& value = "", bool chevron = true);
    void stepper(const string& s, const string& value, Act less, Act more);
    void slider(const string& s, double v, function<void(double)> set, const string& value = "");
    void meter(Rect r, double v);
    void line(int left = 0);
    void blank(const string& icon, const string& title, const string& text, const string& action = "", Act tap = nullptr);
    void tag(const string& s, const string& icon, bool dark);
    void chips(const vector<string>& s, function<bool(int)> on, function<void(int)> tap);
};

struct Screen {
    virtual ~Screen() {}
    int scroll = 0, tall = 0; bool fresh = true, inside = false; /* one more of a sheet: it goes back to the one below */
    virtual string title() { return ""; }
    virtual bool big() { return false; }           // the large title of the first screens
    virtual bool whole() { return false; }         // takes the whole screen, with no bars
    virtual void bar(Ui&, Rect) {}                 // what goes at the right of the title
    virtual void top(Ui&) {}                       // stays while the rest scrolls
    virtual void body(Ui&) {}
    virtual void bottom(Ui&) {}                    // a button that stays at the foot
    virtual void paint(Canvas&, Ui&) {}            // for `whole`
    virtual void start() {}                        // the first time it is seen
    virtual void back() {}                         // seen again
    virtual bool key(Key) { return false; }
    virtual bool closes() { return true; }         // asked before going back
    virtual void drag(int, int, int, int) {}
    virtual void end() {}
    virtual void swipe(int, int) {}
    virtual void drop(int, int) {}
    virtual void tick() {}                         // many times a second, while it is in front
};
typedef std::shared_ptr<Screen> Page;

// ---- The whole app
struct Choice { string icon, text; Act act; bool on = false, danger = false; };
namespace app {
    void redraw(Ink how = Ink::page);
    void go(Page p);            // one more on this tab
    void present(Page p);       // over everything, from below
    void leave();               // the one on top
    void tab(int i); int tab();
    void root(vector<Page> tabs);
    void say(const string& s);
    void menu(const string& title, vector<Choice> c);
    void ask(const string& title, const string& text, const string& yes, Act act);
    /// Brings the keyboard up. `each` is told of every change, `done` at the end.
    void type(string* into, function<void()> each, function<void()> done, bool secret = false);
    bool typing(const string* into); void stopTyping();
    Page current();
}
