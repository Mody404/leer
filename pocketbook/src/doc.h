#pragma once
#include "model.h"
#include <mupdf/fitz.h>
struct Look { string font = "Literata"; double size = 1.1; bool bold = false; int align = 0; double spacing = 0, margins = 1, paragraphs = 0; bool night = false; bool trim = false; };
struct Spot { int ch = 0, page = 0; bool operator==(const Spot& o) const { return ch == o.ch && page == o.page; } bool operator<(const Spot& o) const { return ch != o.ch ? ch < o.ch : page < o.page; } };
struct Entry { string title; int level; Spot at; string uri; bool loose = false; }; // loose: the page inside the chapter is not known yet, only the chapter
struct Hit { Spot at; string before, text, after; };
/// The words of a page, each letter with its place.
struct Letters { vector<uint32_t> c; vector<Rect> at; vector<int> line; string text(int a, int b) const; };
struct Doc {
    string path, id, language = "es"; bool pdf = false; string problem; Look look; int w = 0, h = 0, head = 0; // the room above the text
    ~Doc(); bool open(const string& path, bool pdf);
    void lay(const Look& l, int w, int h);
    int chapters(); int pages(int ch); Spot last(); bool next(Spot& s, int by);
    bool draw(Spot s, Canvas& c);
    const Letters& letters(Spot s);
    double within(Spot s); double whole(Spot s); Spot at(double whole);
    string locate(Spot s, const string& text = "", const string& before = "", const string& after = ""); // as the other apps write it
    std::optional<Spot> find(const string& location, double progress, const string& text = ""); 
    /// Where a mark is on this page, if it is: from which letter to which.
    std::optional<std::pair<int, int>> range(const json& mark, Spot s);
    const vector<Entry>& contents(); string chapter(Spot s); Spot place(int entry); bool link(Spot s, int x, int y, string& out, Spot& to);
    std::optional<Hit> search(const string& what, Spot& from); string words(Spot s); string note(const string& uri);
    std::optional<Pic> pictureAt(Spot s, int x, int y);
private:
    fz_document* doc = nullptr; vector<string> hrefs; string navText, navDir; vector<double> weight; vector<Entry> toc; bool tocDone = false; std::map<Spot, Letters> cache; std::map<Spot, fz_matrix> fits; fz_matrix fit(fz_page* p, Spot s); int hrefAt(const string& h); void settle(Entry& e); void readSpine(fz_context*, fz_archive*);
};
