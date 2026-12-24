#pragma once
#include "model.h"
#include <mupdf/fitz.h>
struct Look { string font = "Literata"; double size = 1.1; bool bold = false; int align = 0; double spacing = 0, margins = 1, paragraphs = 0; bool night = false; bool trim = false; double letters = 0, words = 0; bool hyphens = true; int cols = 1; bool wide = false; };
/// `part` is for a PDF as wide as the screen, whose pages do not fit from top to bottom.
struct Spot { int ch = 0, page = 0, part = 0; bool operator==(const Spot& o) const { return ch == o.ch && page == o.page && part == o.part; } bool operator<(const Spot& o) const { return ch != o.ch ? ch < o.ch : page != o.page ? page < o.page : part < o.part; } bool sheet(const Spot& o) const { return ch == o.ch && page == o.page; } };
struct Entry { string title; int level; Spot at; string uri; bool loose = false; }; // loose: the page inside the chapter is not known yet, only the chapter
struct Hit { Spot at; string before, text, after; };
/// The words of a page, each letter with its place.
struct Letters { vector<uint32_t> c; vector<Rect> at; vector<int> line; string text(int a, int b) const; }; // 0xAD: a hyphen that is only there because the line ends
struct Doc {
    string path, id, language = "es"; bool pdf = false; string problem; Look look; int w = 0, h = 0, head = 0; // the room above the text
    string pass; bool locked = false; ~Doc(); bool open(const string& path, bool pdf, const string& pass = "");
    /// The files of the text, one for each chapter.
    const vector<string>& files() const { return hrefs; }
    /// The chapter of a place, or -1. Does not lay anything out, as finding its page does.
    int chapterOf(const string& location) { json j = parse(location); return j.is_object() ? hrefAt(str(j, "href")) : -1; }
    int parts(Spot s); int across() const { return std::max(1, look.cols); }
    /// The page on the left, when two are seen at once.
    Spot even(Spot s) const { if (look.cols > 1) s.page -= s.page % look.cols; return s; }
    void lay(const Look& l, int w, int h);
    int chapters(); int pages(int ch); Spot last(); bool next(Spot& s, int by);
    bool draw(Spot s, Canvas& c);
    const Letters& letters(Spot s);
    double within(Spot s); double whole(Spot s); Spot at(double whole);
    string locate(Spot s, const string& text = "", const string& before = "", const string& after = "", double part = 0); // as the other apps write it
    std::optional<Spot> find(const string& location, double progress, const string& text = ""); 
    /// Where a mark is on this page, if it is: from which letter to which.
    std::optional<std::pair<int, int>> range(const json& mark, Spot s);
    const vector<Entry>& contents(); string chapter(Spot s); Spot place(int entry); bool link(Spot s, int x, int y, string& out, Spot& to);
    std::optional<Hit> search(const string& what, Spot& from); string words(Spot s); string note(const string& uri);
    std::optional<Pic> pictureAt(Spot s, int x, int y);
private:
    fz_document* doc = nullptr; vector<string> hrefs; string navText, navDir; vector<double> weight; vector<Entry> toc; bool tocDone = false; std::map<Spot, Letters> cache; std::map<Spot, fz_matrix> fits; fz_rect area(fz_page* p); fz_matrix fit(fz_page* p, Spot s); std::map<int, int> tallness; int hrefAt(const string& h); std::map<int, int> counted; double scale = 1; string source; int sourceOf = -1; void soften(Letters& l, int ch); void settle(Entry& e); void readSpine(fz_context*, fz_archive*);
};
