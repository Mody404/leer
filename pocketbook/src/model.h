#pragma once
#include "ui.h"
struct Reply { int status = 0; string body; int64_t date = 0; bool ok() const { return status >= 200 && status < 300; } /* something empty when it is not what it should be */ json j() const { json v = parse(body); return v.is_discarded() || v.is_null() ? json::object() : v; } string message() const; };
/// What this device knows and keeps, and how it gets in step with the server.
struct Model {
    json conf, own, base, places, marks, up, sessions, days, kept, notices; int64_t shift = 0; /* what has to be added to this clock to get the server's */ int changes = 0;
    void load(); void save(const char* what);
    // The server
    bool signedIn() { return !str(conf, "token").empty(); }
    json user() { return of(conf, "user", json::object()); } bool admin() { return str(user(), "role") == "admin"; }
    string server() { return str(conf, "server"); }
    Reply call(const string& method, const string& path, const json& body = json(), const string& toFile = "", function<bool(double)> step = nullptr, const string& fromFile = "");
    void ask(const string& method, const string& path, const json& body, function<void(Reply)> then);
    void get(const string& path, function<void(Reply)> then) { ask("GET", path, json(), then); }
    static Reply plainGet(const string& url);
    void signIn(const string& server, const string& name, const string& pass, const string& code, function<void(string)> then);
    void signOut();
    // Reading
    double progress(const json& book); bool finished(const json& book);
    json place(const string& id) { return of(places, id, json::object()); }
    void setPlace(const string& id, const string& location, double p, bool done);
    void openPlace(const string& id, function<void(json now, json before)> then);
    void mark(const json& m); void unmark(const string& book, const string& id); void fetchMarks(const string& book, function<void()> then);
    void learnClock(int64_t date); bool clockSure = false;
    void read(const json& book, int64_t from, int64_t to, double p0, double p1);
    int secondsOn(const string& day) { return int(num(days, day.c_str())); }
    int streak();
    void sync(); void syncOwn(function<void()> then = nullptr);
    // What the person says of the books
    bool wished(const string& id); void wish(const json& book, bool on);
    json opinion(const string& id) { return of(own["opinions"], id, json::object()); } void say(const json& book, json o);
    void hide(const string& id); bool hidden(const string& id);
    void changedOwn();
    // The files
    bool has(const string& id) { return kept.contains(id) && exists(file(kept[id])); }
    string file(const json& book); void keep(const json& book, function<void(bool)> then = nullptr); void drop(const string& id);
    std::map<string, double> coming; std::set<string> stopped;
    /// Those that wait for their turn, kept in conf["cola"]: they come one by one, so that there is always room to ask for something else.
    json& queue() { json& q = conf["cola"]; if (!q.is_array()) q = json::array(); return q; } bool waiting(const string& id);
    void keepAll(const vector<json>& books, bool told = true); void unqueue(const string& id); void unqueueAll(); void pump(bool again = false); bool stuck = false;
    /// The next of a series before it is needed, what is put in "Quiero leer", and away with what is read.
    void byItself(); void ended(const json& book); double room();
    /// How far each book has been read, wherever one goes afterwards.
    double farthest(const string& id) { return num(of(conf, "lejos", json::object()), id.c_str()); }
    json plan(const string& id); void setPlan(const string& id, const string& until);
    // Several people on one device
    struct Person { string server, name, token; json user; }; vector<Person> people(); void change(int person); void forget(int person); void remember();
    /// Asks for it when it is not here; draws again when it comes.
    const Pic* cover(const json& book, int w, int h);
    void news();
    string dir, userDir;
private:
    void bring(const json& book, function<void(bool)> then);
};
extern Model me;
json slim(const json& book);
string authorsOf(const json& b);
struct Series { string name; double number = -1; Series(const string& s); };
bool sameBook(const string& title, const vector<string>& authors, const json& b);
/// The one that follows in its series, of all these.
json nextOf(const json& book, const vector<json>& all);
vector<json> list(const json& j);
vector<json> keptBooks();
json merge(const json& mine, const json& theirs, const json& was);
