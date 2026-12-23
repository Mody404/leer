#pragma once
#include "screens.h"
#include "passage.h"
/// The text of the open book up to the page in front, read apart and kept.
struct Texts { double done = 0; function<void(bool page, function<void(const vector<string>&)>)> ask; void get(bool page, function<void(const vector<string>&)> then) { ask(page, then); } };
Page whoPage(std::shared_ptr<Texts> t, const string& name); Page namesPage(std::shared_ptr<Texts> t, const string& language);
Page meaningPage(const string& word, const string& language, bool wiki = false); Page translatePage(const string& text, const string& from);
