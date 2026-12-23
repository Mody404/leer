#pragma once
#include "screens.h"
/// How far to read today to finish a book by its day.
struct Goal { bool on = false, met = false, late = false; string until; int left = 0; double today = 0; };
Goal goalOf(const json& book); string goalText(const json& book);
string foresee(const json& book);
/// The parts of the first screen, in the order of whoever reads, and whether they are shown.
vector<std::pair<string, bool>> homeParts();
/// Leaves a file where it can be found from a computer. Returns what to call that place, or nothing.
string shareFile(const string& name, const string& data);
