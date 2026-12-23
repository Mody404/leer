#pragma once
#include "base.h"
/// What is done with the words of a book, always up to where someone has read.
struct Name { string text; int times; };
/// Those who, and the places that, have come up, the most named first. Capitals tell: a word that only has one after a full stop is not a name.
vector<Name> names(const vector<string>& chapters, const string& language);
struct Mention { string before, match, after; int chapter; };
vector<Mention> mentions(const string& name, const vector<string>& chapters);
/// The end of what was read, in whole sentences.
string lastRead(const vector<string>& chapters, size_t most = 1400);
/// Where some words of a page are in the text of its chapter: as a number of bytes, or -1. `about` says how far to look for it, from 0 to 1.
long placeOf(const string& text, const string& words, double about, bool end);
/// The text of some files of a book, a line for each paragraph. Not on the main thread: it takes a while.
vector<string> bookTexts(const string& path, const vector<string>& files);
/// The same of the pages of a PDF, from the first to `last`.
vector<string> pdfTexts(const string& path, const string& pass, int last, function<bool(double)> step);
