// Reads triples {mine, theirs, was}, one to a line, and writes how this app puts them together. See prueba-mezcla.py.
#include "model.h"
#include <iostream>
#include <unistd.h>
int main() { string l; while (std::getline(std::cin, l)) { json j = parse(l); std::cout << merge(j["mine"], j["theirs"], j["was"].is_null() ? json::object() : j["was"]).dump() << "\n"; } std::cout.flush(); _exit(0); }
