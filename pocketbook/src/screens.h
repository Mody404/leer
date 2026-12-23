#pragma once
#include "model.h"
struct Question { string title, text, category, author, series, status = "all", sort = "title", format; string path(int page) const; };
Page bookPage(const json& b); Page shelfPage(const Question& q); Page seriesPage(const string& name); Page listPage(const string& kind); Page listsPage(); Page notebookPage(); Page wordsPage(); Page noticesPage(); Page accountPage(); Page loginPage(); Page gapsPage(); Page askingPage(const string& text = ""); Page genresPage(); Page writersPage();
Page opinionPage(const json& b); Page reportPage(const json& b, const string& place); Page recommendPage(const json& b); Page notePage(const json& m, function<void(json)> done); Page askPage(const string& title, const string& hint, function<void(string)> done, bool secret = false); Page textPage(const string& title, const string& text, const string& action, Act act); Page lightPage(); Page endingPage(const json& b); Page addToListPage(const json& b);
Page adminPage(); Page profilePage(); Page tastesPage(); vector<string> likedWords();
Page homeTab(); Page discoverTab(); Page libraryTab(); Page downloadsTab(); Page recapTab();
void read(const json& b, const string& where = "", const string& text = "");
void bookMenu(const json& b);
// Pieces
void drawCover(Ui& u, Rect r, const json& b); void shelfRow(Ui& u, const vector<json>& l, int width, bool meter = false, function<string(const json&)> note = nullptr); void grid(Ui& u, const vector<json>& l, int columns); void bookLine(Ui& u, const json& b, const string& under = "", Act tap = nullptr); void trouble(Ui& u, const string& t, Act again); void bigCover(Ui& u, const json& b, int width);
vector<json> list(const json& j);
/// A long answer, page after page.
struct Pages { Question q; vector<json> items; int total = -1, page = 0; bool going = false; string problem; void start(const Question& q); void more(); void foot(Ui& u); std::shared_ptr<int> live = std::make_shared<int>(0); };
