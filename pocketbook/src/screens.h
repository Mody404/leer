#pragma once
#include "model.h"
struct Question { string title, text, category, author, series, status = "all", sort = "title", format; bool here = false; string path(int page) const; bool plain() const { return status == "all" && format.empty() && sort == "title" && !here; } };
Page bookPage(const json& b); Page shelfPage(const Question& q); Page seriesPage(const string& name); Page listPage(const string& kind); Page listsPage(); Page notebookPage(); Page wordsPage(); Page noticesPage(); Page accountPage(); Page loginPage(); Page gapsPage(); Page askingPage(const string& text = ""); Page genresPage(); Page writersPage();
Page opinionPage(const json& b); Page reportPage(const json& b, const string& place); Page recommendPage(const json& b); Page notePage(const json& m, function<void(json)> done); Page askPage(const string& title, const string& hint, function<void(string)> done, bool secret = false); Page textPage(const string& title, const string& text, const string& action, Act act); Page lightPage(); Page endingPage(const json& b); Page addToListPage(const json& b);
Page adminPage(); Page autoPage(const string& kind); Page ratedPage(); Page yearPage(); Page medalsPage(); Page partsPage(); Page diagnosisPage(); Page newsPage(); Page backupPage(); Page peoplePage(); Page storagePage(); Page planPage(const json& b); Page filtersPage(Question* q, function<void()> changed, function<void()> several); Page pickPage(const string& title, function<void(json)> done); Page booksPage(); Page libraryHealthPage(); Page logPage(); Page editBookPage(const string& id);
/// Those that come next in the series someone follows.
void sequels(function<void(vector<json>)> then);
void startedBooks(function<void(vector<json>)> then); Page profilePage(); Page tastesPage(); vector<string> likedWords();
Page homeTab(); Page discoverTab(); Page libraryTab(); Page downloadsTab(); Page recapTab();
void read(const json& b, const string& where = "", const string& text = "");
void bookMenu(const json& b);
// Pieces
/// Choosing several books at once: while it is on, touching one marks it.
struct Choosing { bool on = false; vector<json> in; bool has(const string& id) const; void flip(const json& b); void stop() { on = false; in.clear(); } string title() const; };
extern Choosing* choosing;
struct ChoosingIn { Choosing* was; ChoosingIn(Choosing& c) : was(choosing) { choosing = &c; } ~ChoosingIn() { choosing = was; } };
void chooseBar(Ui& u, Choosing& c, bool downloads = false);
/// Icons with their name under them, side by side.
void iconRow(Ui& u, const vector<std::tuple<string, string, Act>>& k, bool on = true);
void drawCover(Ui& u, Rect r, const json& b); void shelfRow(Ui& u, const vector<json>& l, int width, bool meter = false, function<string(const json&)> note = nullptr); void grid(Ui& u, const vector<json>& l, int columns); void bookLine(Ui& u, const json& b, const string& under = "", Act tap = nullptr); void trouble(Ui& u, const string& t, Act again); void bigCover(Ui& u, const json& b, int width);
vector<json> list(const json& j);
/// A long answer, page after page.
struct Pages { bool local = false, all = false; int first = 0; /* those before, when it begins in the middle */ vector<json> before; void earlier(); void above(Ui& u); Question q; vector<json> items; int total = -1, page = 0; bool going = false; string problem; void start(const Question& q); void more(); void foot(Ui& u); std::shared_ptr<int> live = std::make_shared<int>(0); };
