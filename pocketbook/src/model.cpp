#include <mutex>
#include "model.h"
#include <curl/curl.h>
#include <algorithm>
#include <regex>
#include <sys/statvfs.h>
#include <unistd.h>
Model me;
static bool reading() { auto p = app::current(); return p && p->whole(); }
static const json* byId(const json& l, const string& id);
static const char* AGENT = "Leer/1 (PocketBook)";
static json at(const string& p, json def) { json j = parse(readFile(p)); return j.is_discarded() || (!def.is_null() && j.type() != def.type()) ? def : j; }
static json noOwn() { return {{"app", "leer-copia"}, {"version", 1}, {"lists", json::array()}, {"opinions", json::object()}, {"words", json::array()}, {"wished", json::array()}, {"hidden", json::array()}, {"days", json::object()}, {"finished", json::array()}}; }
string Reply::message() const { if (!status) return tr("Sin conexión con el servidor"); string m = str(j(), "message"); return m.empty() ? tr("No se ha podido completar") : trKnown(m); }

static void tellWho(const json& conf); static bool whole(json& own);
void Model::load() {
    dir = plat->home(); makeDirs(dir); conf = at(dir + "/ajustes.json", json::object()); if (!conf.contains("device")) { conf["device"] = uuid(); } tellWho(conf);
    userDir = dir + "/usuario-" + std::to_string(int(num(user(), "id")));
    // The same number may be someone else in another server.
    if (signedIn()) { string of = userDir + "/servidor.txt", s = trim(readFile(of)); if (!s.empty() && s != server()) { userDir += "-" + std::to_string(std::hash<string>()(server()) % 100000); makeDirs(userDir); } else if (s.empty()) { makeDirs(userDir); writeFile(of, server()); } }
     makeDirs(userDir); makeDirs(dir + "/portadas"); makeDirs(dir + "/libros");
    auto f = [&](const char* n, json d) { return at(userDir + "/" + n + ".json", d); };
    own = f("suyo", json()); base = f("suyo-visto", json::object()); /* Lost or broken here is not taken away: without what was agreed on, everything comes back from the server. */ if (!own.is_object()) { own = noOwn(); base = json::object(); } shift = int64_t(num(conf, "reloj")); places = f("sitios", json::object()); marks = f("marcas", json::object()); up = f("por-enviar", {{"marks", json::object()}, {"gone", json::array()}}); sessions = f("sesiones", json::array()); days = f("dias", json::object()); notices = f("avisos", {{"list", json::array()}, {"seen", json::object()}});
    kept = at(dir + "/descargas.json", json::object());
}
void Model::save(const char* w) {
    string n = w; auto put = [&](const string& p, const json& j) { if (!writeFile(p, j.dump(-1, ' ', false, json::error_handler_t::replace))) app::say(tr("No queda sitio en el dispositivo")); };
    if (n == "conf") tellWho(conf); if (n == "conf") put(dir + "/ajustes.json", conf); else if (n == "kept") put(dir + "/descargas.json", kept); else if (n == "own") { put(userDir + "/suyo.json", own); put(userDir + "/suyo-visto.json", base); }
    else if (n == "places") put(userDir + "/sitios.json", places); else if (n == "marks") { put(userDir + "/marcas.json", marks); put(userDir + "/por-enviar.json", up); } else if (n == "days") { put(userDir + "/dias.json", days); put(userDir + "/sesiones.json", sessions); } else if (n == "notices") put(userDir + "/avisos.json", notices);
}

// ---- Asking
struct Into { string* s; FILE* f; int64_t got = 0; };
static size_t took(char* d, size_t a, size_t b, void* u) { auto* i = (Into*)u; size_t n = a * b; i->got += int64_t(n); if (i->f) return fwrite(d, 1, n, i->f); if (i->s->size() + n > (32u << 20)) return 0; i->s->append(d, n); return n; }
static size_t header(char* d, size_t a, size_t b, void* u) { string h(d, a * b); if (h.size() > 6 && fold(h.substr(0, 5)) == "date:") *(int64_t*)u = int64_t(curl_getdate(trim(h.substr(5)).c_str(), nullptr)) * 1000; return a * b; }
static int stepped(void* u, curl_off_t all, curl_off_t now, curl_off_t up, curl_off_t sent) { if (up > 0 && sent < up) { all = up; now = sent; } auto* f = (function<bool(double)>*)u; return (*f)(all > 0 ? double(now) / double(all) : 0) ? 0 : 1; }
static Reply http(const string& method, const string& url, const vector<string>& heads, const string& body, const string& toFile, function<bool(double)> step, const string& fromFile = "") {
    static bool once = (curl_global_init(CURL_GLOBAL_DEFAULT), true); (void)once; static thread_local CURL* c = nullptr; if (!c) c = curl_easy_init(); else curl_easy_reset(c);
    Reply r; Into in{&r.body, nullptr}; string part = toFile + ".parte"; if (!toFile.empty()) { in.f = fopen(part.c_str(), "wb"); if (!in.f) return r; }
    curl_slist* l = nullptr; for (auto& h : heads) l = curl_slist_append(l, h.c_str());
    Asset ca = asset("cacert.pem"); curl_blob b{(void*)ca.data, ca.size, CURL_BLOB_NOCOPY}; curl_easy_setopt(c, CURLOPT_CAINFO_BLOB, &b);
    curl_easy_setopt(c, CURLOPT_URL, url.c_str()); curl_easy_setopt(c, CURLOPT_USERAGENT, AGENT); curl_easy_setopt(c, CURLOPT_NOSIGNAL, 1L); curl_easy_setopt(c, CURLOPT_CONNECTTIMEOUT, 12L); curl_easy_setopt(c, CURLOPT_PROTOCOLS_STR, "http,https");
    if (toFile.empty()) curl_easy_setopt(c, CURLOPT_TIMEOUT, 30L); else { curl_easy_setopt(c, CURLOPT_LOW_SPEED_LIMIT, 200L); curl_easy_setopt(c, CURLOPT_LOW_SPEED_TIME, 40L); }
    if (method != "GET") { curl_easy_setopt(c, CURLOPT_CUSTOMREQUEST, method.c_str()); if (!body.empty()) { curl_easy_setopt(c, CURLOPT_POSTFIELDS, body.c_str()); curl_easy_setopt(c, CURLOPT_POSTFIELDSIZE, long(body.size())); } }
    FILE* from = nullptr; if (!fromFile.empty()) { from = fopen(fromFile.c_str(), "rb"); if (!from) { curl_slist_free_all(l); return r; } curl_easy_setopt(c, CURLOPT_UPLOAD, 1L); curl_easy_setopt(c, CURLOPT_READDATA, from); curl_easy_setopt(c, CURLOPT_INFILESIZE_LARGE, curl_off_t(fileSize(fromFile))); curl_easy_setopt(c, CURLOPT_CUSTOMREQUEST, method.c_str()); curl_easy_setopt(c, CURLOPT_TIMEOUT, 1800L); }
    if (l) curl_easy_setopt(c, CURLOPT_HTTPHEADER, l); curl_easy_setopt(c, CURLOPT_WRITEFUNCTION, took); curl_easy_setopt(c, CURLOPT_WRITEDATA, &in); curl_easy_setopt(c, CURLOPT_HEADERFUNCTION, header); curl_easy_setopt(c, CURLOPT_HEADERDATA, &r.date);
    if (step) { curl_easy_setopt(c, CURLOPT_NOPROGRESS, 0L); curl_easy_setopt(c, CURLOPT_XFERINFOFUNCTION, stepped); curl_easy_setopt(c, CURLOPT_XFERINFODATA, &step); }
    CURLcode e = curl_easy_perform(c); long st = 0; curl_off_t size = -1; curl_easy_getinfo(c, CURLINFO_RESPONSE_CODE, &st); curl_easy_getinfo(c, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, &size); curl_slist_free_all(l); if (from) fclose(from);
    if (e == CURLE_OK) r.status = int(st); else fprintf(stderr, "red: %s\n", curl_easy_strerror(e));
    if (in.f) { bool ok = fclose(in.f) == 0 && r.ok() && (size < 0 || in.got == size); if (!ok || rename(part.c_str(), toFile.c_str())) { unlink(part.c_str()); if (r.ok()) r.status = 0; } }
    return r;
}
// What the other threads need to ask, apart: the rest of the settings change while they work.
struct Asker { string server, token; }; static std::mutex whoMx; static Asker who;
static void tellWho(const json& conf) { std::lock_guard<std::mutex> l(whoMx); who = {str(conf, "server"), str(conf, "token")}; }
static Asker whoNow() { std::lock_guard<std::mutex> l(whoMx); return who; }
static bool still(const Asker& w) { Asker n = whoNow(); return n.token == w.token && n.server == w.server; }
/// While it lasts, this thread asks for whoever began: another person may take the device halfway, and what is of one must not reach the other.
static thread_local const Asker* speaking = nullptr; struct AsOne { const Asker* was = speaking; AsOne(const Asker& w) { speaking = &w; } ~AsOne() { speaking = was; } };
Reply Model::call(const string& m, const string& p, const json& b, const string& f, function<bool(double)> step, const string& from) {
    vector<string> h = {"X-Leer-Device: " + urlEncode("PocketBook")}; Asker w = speaking ? *speaking : whoNow(); if (!w.token.empty()) h.push_back("Authorization: Bearer " + w.token); string d; if (!b.is_null()) { d = b.dump(-1, ' ', false, json::error_handler_t::replace); h.push_back("Content-Type: application/json"); }
    if (!from.empty()) h.push_back("Content-Type: application/octet-stream"); Reply r = http(m, w.server + "/leer/api" + p, h, d, f, step, from);
    // Something else may answer "all good" with a page of its own.
    if (r.ok() && f.empty() && p.find("/cover") == string::npos && r.status != 204 && parse(r.body).is_discarded()) r.status = 0;
    return r;
}
void Model::ask(const string& m, const string& p, const json& b, function<void(Reply)> then) {
    if (!plat->connect(false)) { onMain([=] { then(Reply{}); }); return; }
    Asker w = whoNow(); later<Reply>([=] { AsOne one(w); return call(m, p, b); }, [=](Reply r) { if (!still(w)) return; if (m != "GET" || p.rfind("/progress/", 0) == 0) learnClock(r.date); if (r.status == 401 && signedIn() && p.rfind("/auth", 0) != 0 && p != "/me/password") { signOut(); app::say(tr("La sesión ha caducado. Entra otra vez.")); return; } then(r); });
}
Reply Model::plainGet(const string& u) { return http("GET", u, {}, "", "", nullptr); }
void Model::signIn(const string& s, const string& name, const string& pass, const string& code, function<void(string)> then) {
    string at = trim(s); while (!at.empty() && at.back() == '/') at.pop_back(); size_t cutAt = at.find("/leer"); if (cutAt != string::npos) at = at.substr(0, cutAt); if (at.find("://") == string::npos) at = "https://" + at;
    if (!plat->connect(true)) { then(tr("No hay conexión a internet")); return; }
    conf["server"] = at; conf.erase("token"); tellWho(conf); json b; string p = "/auth/login"; if (!code.empty()) { p = "/auth/code"; b = {{"code", code}}; if (!name.empty()) { b["username"] = name; b["password"] = pass; } } else b = {{"username", name}, {"password", pass}};
    later<Reply>([=] { Reply h = call("GET", "/health"); if (!yes(h.j(), "ok")) { h.status = h.status ? 599 : 0; return h; } return call("POST", p, b); }, [=](Reply r) {
        json j = r.j(); if (r.status == 599) { then(tr("Ahí no contesta un servidor de Ratona")); return; } if (!r.ok()) { then(r.message()); return; } if (yes(j, "invited")) { then("invited"); return; }
        conf["token"] = str(j, "token"); conf["user"] = j["user"]; remember(); save("conf"); load(); then(""); });
}
void Model::signOut() { json& l = conf["personas"]; if (l.is_array()) for (auto& p : l) if (str(p, "server") == server() && num(of(p, "user", json::object()), "id") == num(user(), "id")) p.erase("token"); conf["cola"] = json::array(); conf.erase("token"); conf.erase("user"); save("conf"); load(); extern void showLogin(); showLogin(); }
// ---- Several people
void Model::remember() { if (!signedIn()) return; json o = json::array({{{"server", server()}, {"token", str(conf, "token")}, {"user", user()}}}); for (auto& p : of(conf, "personas", json::array())) if (str(p, "server") != server() || num(of(p, "user", json::object()), "id") != num(user(), "id")) o.push_back(p); conf["personas"] = o; }
vector<Model::Person> Model::people() { vector<Person> o; for (auto& p : of(conf, "personas", json::array())) { json u = of(p, "user", json::object()); o.push_back({str(p, "server"), str(u, "username"), str(p, "token"), u}); } return o; }
void Model::change(int i) { auto l = people(); if (i < 0 || i >= int(l.size())) return; conf["cola"] = json::array(); for (auto& e : coming) stopped.insert(e.first); conf["server"] = l[size_t(i)].server; conf["name"] = l[size_t(i)].name; if (l[size_t(i)].token.empty()) { conf.erase("token"); conf.erase("user"); save("conf"); load(); extern void showLogin(); showLogin(); return; } conf["token"] = l[size_t(i)].token; conf["user"] = l[size_t(i)].user; remember(); save("conf"); load(); changes++; extern void showApp(); showApp(); sync(); syncOwn(); news(); }
void Model::forget(int i) { json& l = conf["personas"]; if (l.is_array() && i >= 0 && i < int(l.size())) l.erase(size_t(i)); save("conf"); }

// ---- Reading
double Model::progress(const json& b) { string id = str(b, "id"); return places.contains(id) ? num(places[id], "progress") : num(b, "progress"); }
bool Model::finished(const json& b) { string id = str(b, "id"); return places.contains(id) ? yes(places[id], "finished") : yes(b, "finished"); }
static const int64_t SLACK = 600000;
void Model::setPlace(const string& id, const string& l, double p, bool done) { json had = place(id); int64_t t = nowMs() + shift, last = int64_t(num(had, "updatedAt"));
    // One written with the clock ahead would beat every other device until its day comes.
    if (!conf.contains("reloj") || last <= t + SLACK) t = std::max(t, last + 1);
    json n = {{"location", l}, {"progress", std::min(1.0, std::max(0.0, p))}, {"updatedAt", t}, {"finished", done}, {"dirty", true}}; if (had.contains("antes")) n["antes"] = had["antes"]; if (had.contains("base")) n["base"] = had["base"]; else if (had.empty()) n["base"] = 0; else if (!yes(had, "dirty")) n["base"] = last;
    places[id] = n; save("places"); changes++; }
/// The server's clock is the good one: that of a device that has been without battery may say any year. As in the iPhone app.
void Model::learnClock(int64_t date) {
    if (!date) return; int64_t o = date - nowMs(); if (o > -120000 && o < 120000) o = 0; bool first = !conf.contains("reloj"); clockSure = true; if (!first && std::abs(shift - o) < 60000) return;
    shift = o; conf["reloj"] = o; save("conf"); if (!first || !o) return; bool some = false;
    for (auto& e : places) if (yes(e, "dirty")) { int64_t at = int64_t(num(e, "updatedAt")); e["updatedAt"] = std::max(int64_t(num(e, "base")) + 1, std::min(at + o, nowMs() + o)); some = true; } if (some) save("places");
}
/// What the server says, as it is kept here.
static json adopted(const json& t) { return {{"location", str(t, "location")}, {"progress", num(t, "progress")}, {"updatedAt", int64_t(num(t, "updatedAt"))}, {"finished", yes(t, "finished")}, {"base", int64_t(num(t, "updatedAt"))}}; }
void Model::openPlace(const string& id, function<void(json, json)> then) {
    json mine = place(id); auto answered = std::make_shared<bool>(false);
    get("/progress/" + urlEncode(id), [=](Reply r) {
        if (*answered) return; *answered = true; json t = r.j();
        json lost = of(mine, "antes", json::object()); if (places.contains(id) && places[id].erase("antes")) save("places");
        bool ahead = !yes(mine, "dirty") && num(mine, "updatedAt") > double(nowMs() + shift + SLACK);
        if (r.ok() && t.is_object() && t.contains("location") && (num(t, "updatedAt") > num(mine, "updatedAt") || ahead)) { places[id] = adopted(t); save("places"); json from = lost.empty() ? mine : lost; then(t, str(from, "location") == str(t, "location") ? json::object() : from); return; }
        // Already sent, and yet it is not there: the server was put back from a copy.
        if (!mine.empty() && !yes(mine, "dirty") && (r.status == 404 || (r.ok() && num(t, "updatedAt") < num(mine, "updatedAt") && str(t, "location") != str(mine, "location"))) && places.contains(id)) { places[id]["dirty"] = true; save("places"); }
        then(mine, str(lost, "location") == str(mine, "location") ? json::object() : lost); });
}
static json* findMark(json& l, const string& id) { for (auto& m : l) if (str(m, "id") == id) return &m; return nullptr; }
void Model::mark(const json& m) { string b = str(m, "bookId"), id = str(m, "id"); json& l = marks[b]; if (!l.is_array()) l = json::array(); if (auto* o = findMark(l, id)) *o = m; else l.push_back(m); up["marks"][id] = m; { json w = json::array(); for (auto& x : up["gone"]) if (x != id) w.push_back(x); up["gone"] = w; } /* put back after taking it away */ save("marks"); sync(); }
void Model::unmark(const string& b, const string& id) { json& l = marks[b]; if (l.is_array()) for (size_t i = 0; i < l.size(); i++) if (str(l[i], "id") == id) { l.erase(i); break; } up["marks"].erase(id); up["gone"].push_back(id); save("marks"); sync(); }
void Model::fetchMarks(const string& b, function<void()> then) {
    get("/books/" + urlEncode(b) + "/bookmarks", [=](Reply r) { json t = r.j(); if (r.ok() && t.is_array()) {
        json out = json::array(); std::set<string> gone; for (auto& g : up["gone"]) gone.insert(g.get<string>()); for (auto& m : t) if (!gone.count(str(m, "id")) && !up["marks"].contains(str(m, "id"))) out.push_back(m); for (auto& m : up["marks"]) if (str(m, "bookId") == b) out.push_back(m); marks[b] = out; save("marks"); } then(); });
}
void Model::read(const json& b, int64_t f, int64_t t, double p0, double p1) { int s = int((t - f) / 1000); if (s < 5) return; string d = dayOf(f); days[d] = secondsOn(d) + s; sessions.push_back({{"id", uuid()}, {"bookId", str(b, "id")}, {"day", d}, {"startedAt", f + shift}, {"endedAt", t + shift}, {"seconds", s}, {"progressFrom", p0}, {"progressTo", p1}}); save("days"); }
int Model::streak() { int goal = int(num(conf, "goal", 20)) * 60, n = 0; string d = today(); if (secondsOn(d) < goal) d = addDays(d, -1); while (secondsOn(d) >= goal && n < 3000) { n++; d = addDays(d, -1); } return n; }

void Model::sync() {
    static bool going = false, again = false; static std::map<string, int64_t> seen; if (!signedIn()) return; if (going) { again = true; return; } if (!plat->connect(false)) return; Asker w = whoNow();
    json p = json::object(), s = json::array(); std::set<string> look; for (auto& e : places.items()) if (yes(e.value(), "dirty")) { p[e.key()] = e.value(); int64_t ago = nowMs() - seen[w.token + e.key()]; if (ago < 0 || ago > 600000) look.insert(e.key()); } for (size_t i = 0; i < std::min<size_t>(200, sessions.size()); i++) s.push_back(sessions[i]); json m = up["marks"], g = up["gone"]; if (p.empty() && s.empty() && m.empty() && g.empty()) return;
    // The first time, what o'clock it is: with the clock behind, what has just been read would lose to what is old.
    if (!clockSure) { going = true; later<Reply>([=] { AsOne one(w); return call("GET", "/health"); }, [=](Reply r) { going = again = false; if (!r.ok()) { if (!still(w)) sync(); return; } learnClock(r.date); clockSure = true; sync(); }); return; }
    struct Done { std::map<string, json> theirs, passed; std::map<string, int64_t> sent; std::set<string> sess, marks, gone, looked; }; going = true;
    later<Done>([=] { AsOne one(w); Done d; auto final = [](int st) { return st >= 400 && st < 500 && st != 401 && st != 408 && st != 429; };
        for (auto& e : p.items()) { json b = e.value();
            // Another device may have read on since: it is written over, but not forgotten, nor that the book was finished.
            if (look.count(e.key())) { Reply r = call("GET", "/progress/" + urlEncode(e.key())); if (!r.ok() && r.status != 404) { if (final(r.status)) continue; return d; } d.looked.insert(e.key()); json t = r.j(); if (r.ok() && b.contains("base") && num(t, "updatedAt") > num(b, "base") && num(t, "updatedAt") < num(b, "updatedAt")) { d.passed[e.key()] = t; if (yes(t, "finished") && num(b, "progress") > 0) b["finished"] = true; } }
            for (auto k : {"dirty", "base", "antes"}) b.erase(k); Reply r = call("PUT", "/progress/" + urlEncode(e.key()), b); if (r.status == 409) d.theirs[e.key()] = r.j(); else if (r.ok() || final(r.status)) d.sent[e.key()] = int64_t(num(b, "updatedAt")); else return d; }
        if (!s.empty()) { Reply r = call("POST", "/sessions", s); if (r.ok() || final(r.status)) for (auto& x : s) d.sess.insert(str(x, "id")); else return d; }
        for (auto& e : m.items()) { Reply r = call("PUT", "/bookmarks/" + urlEncode(e.key()), e.value()); if (r.ok() || final(r.status)) d.marks.insert(e.key()); else return d; }
        for (auto& x : g) { string id = x.get<string>(); Reply r = call("DELETE", "/bookmarks/" + urlEncode(id)); if (r.ok() || final(r.status)) d.gone.insert(id); else return d; } return d; },
    [=](Done d) { going = false; if (!still(w)) { again = false; sync(); return; } for (auto& id : d.looked) seen[w.token + id] = nowMs();
        for (auto& e : d.passed) if (places.contains(e.first)) { json& o = places[e.first]; if (yes(e.second, "finished") && num(o, "progress") > 0) o["finished"] = true; if (num(e.second, "progress") > num(o, "progress") && str(e.second, "location") != str(o, "location")) o["antes"] = adopted(e.second); o["base"] = int64_t(num(e.second, "updatedAt")); }
        for (auto& e : d.sent) if (places.contains(e.first)) { json& o = places[e.first]; o["base"] = e.second; if (int64_t(num(o, "updatedAt")) == e.second) o.erase("dirty"); }
        // The one that loses is kept too: whoever opens the book is offered to go back to it.
        for (auto& e : d.theirs) if (e.second.is_object() && e.second.contains("location") && places.contains(e.first) && num(places[e.first], "updatedAt") <= num(e.second, "updatedAt")) { json o = places[e.first], n = adopted(e.second); if (str(o, "location") != str(n, "location") && !str(o, "location").empty()) { for (auto k : {"dirty", "base", "antes"}) o.erase(k); n["antes"] = o; } places[e.first] = n; } save("places");
        json l = json::array(); for (auto& x : sessions) if (!d.sess.count(str(x, "id"))) l.push_back(x); if (l.size() != sessions.size()) { sessions = l; save("days"); }
        for (auto& id : d.marks) if (up["marks"].contains(id) && up["marks"][id] == m[id]) up["marks"].erase(id); json w = json::array(); for (auto& x : up["gone"]) if (!d.gone.count(x.get<string>())) w.push_back(x); up["gone"] = w; save("marks"); if (again) { again = false; sync(); } });
}

// ---- The same on every device
template <class F> static json both(const json& mine, const json& theirs, const json& was, F id) {
    auto ids = [&](const json& l) { vector<string> o; for (auto& x : l) o.push_back(id(x)); return o; }; if (ids(mine) == ids(was)) return theirs;
    std::set<string> there, before, seen; for (auto& i : ids(theirs)) there.insert(i); for (auto& i : ids(was)) before.insert(i); seen = before; json out = json::array();
    for (auto& x : mine) { string i = id(x); seen.insert(i); if (there.count(i) || !before.count(i)) out.push_back(x); } for (auto& x : theirs) if (seen.insert(id(x)).second) out.push_back(x); return out;
}
static json arr(const json& j, const char* k) { return j.is_object() && j.contains(k) && j[k].is_array() ? j[k] : json::array(); }
static json obj(const json& j, const char* k) { return j.is_object() && j.contains(k) && j[k].is_object() ? j[k] : json::object(); }
static const json* byId(const json& l, const string& id) { for (auto& x : l) if (str(x, "id") == id) return &x; return nullptr; }
static vector<string> idsOf(const json& l) { vector<string> o; for (auto& x : l) o.push_back(str(x, "id")); return o; }
/// The letters and numbers of a name, to tell when two are the same.
static string nameKey(const string& s) { string o; bool gap = false; for (auto r : runes(fold(s))) { if (r < 128 ? !isalnum(int(r)) : r == 0xA0 || r == 0xA1 || r == 0xBF || r == 0xAB || r == 0xBB || (r >= 0x2010 && r <= 0x203F)) { gap = !o.empty(); continue; } if (gap) o += ' '; gap = false; o += utf8(r); } return o; }
/// Accents tell words apart; capitals do not.
static string wordKey(const json& w) { string o = str(w, "bookId") + '\n'; for (auto r : runes(str(w, "text"))) o += utf8((r >= 'A' && r <= 'Z') || (r >= 0xC0 && r <= 0xDE && r != 0xD7) || (r >= 0x391 && r <= 0x3A9) || (r >= 0x410 && r <= 0x42F) ? r + 32 : r); return o; }
/// yes, no, or nothing said.
static int tri(const json& o, const char* k) { return !o.is_object() || !o.contains(k) || !o[k].is_boolean() ? -1 : o[k].get<bool>() ? 1 : 0; }
static bool sameSaid(const json& a, const json& b) { return num(a, "stars") == num(b, "stars") && str(a, "text") == str(b, "text") && tri(a, "liked") == tri(b, "liked") && tri(a, "shared") == tri(b, "shared"); }
/// The thumb may come from one device and the stars from the other.
static json bothSaid(const json& m, const json& t, const json& w) {
    json o = m; if (num(m, "stars") == num(w, "stars")) o["stars"] = num(t, "stars"); if (str(m, "text") == str(w, "text")) o["text"] = str(t, "text");
    for (auto k : {"liked", "shared"}) if (tri(m, k) == tri(w, k)) { if (tri(t, k) < 0) o.erase(k); else o[k] = tri(t, k) == 1; }
    o["stars"] = int(std::min(5.0, std::max(0.0, num(o, "stars")))); o["text"] = trim(str(o, "text")); bool any = num(o, "stars") > 0 || !str(o, "text").empty(); if (!any || tri(o, "shared") != 1) o.erase("shared");
    if (tri(o, "liked") < 0) { o.erase("book"); if (!any) return m; } else if (!o.contains("book") && t.contains("book")) o["book"] = t["book"]; return o;
}
/// What only one side changed stays as that side left it. Where both did, what is here counts, and a change wins over something taken away.
/// The same as `Backup.merged` in ios/Core, step by step: two that did not agree would be correcting each other for ever (see prueba-mezcla.py).
json merge(const json& mine, const json& theirs, const json& was) {
    // Whatever else, plans are never lost: an app from before them sends everything back without any.
    json plans = obj(theirs, "plans"), pm = obj(mine, "plans"); for (auto& e : pm.items()) if (!plans.contains(e.key()) || num(e.value(), "set") > num(plans[e.key()], "set")) plans[e.key()] = e.value();
    bool known = was.is_object() && !was.empty(); auto has = [](const json& j, const char* k) { return j.contains(k) && !j[k].is_null(); };
    if (known && mine == was) { json o = theirs; if (!plans.empty()) o["plans"] = plans; if (!has(o, "likings") && has(mine, "likings")) o["likings"] = mine["likings"]; return o; }
    auto id = [](const json& b) { return str(b, "id"); }; auto self = [](const json& s) { return s.is_string() ? s.get<string>() : string(); };
    // What is not known here is kept as they have it.
    json out = theirs; out["wished"] = both(arr(mine, "wished"), arr(theirs, "wished"), arr(was, "wished"), id); out["hidden"] = both(arr(mine, "hidden"), arr(theirs, "hidden"), arr(was, "hidden"), self);
    json ml = arr(mine, "lists"), tl = arr(theirs, "lists"), wl = arr(was, "lists"), lists = json::array(); auto same = [](const json& a, const json& b) { return str(a, "name") == str(b, "name") && idsOf(arr(a, "books")) == idsOf(arr(b, "books")); };
    for (auto& l : ml) { auto *b = byId(wl, str(l, "id")), *t = byId(tl, str(l, "id")); json o = l; if (t) { if (b && str(l, "name") == str(*b, "name")) o["name"] = str(*t, "name"); o["books"] = both(arr(l, "books"), arr(*t, "books"), b ? arr(*b, "books") : json::array(), id); } else if (b && same(l, *b)) continue; lists.push_back(o); }
    for (auto& t : tl) if (!byId(ml, str(t, "id"))) {
        if (auto* b = byId(wl, str(t, "id"))) { if (!same(t, *b)) lists.push_back(t); continue; }
        // Made by hand on both, with the same name.
        string n = nameKey(str(t, "name")); size_t len = runes(str(t, "name")).size(); json* twin = nullptr; for (auto& l : lists) if (!twin && !byId(tl, str(l, "id")) && nameKey(str(l, "name")) == n && runes(str(l, "name")).size() == len) twin = &l;
        if (twin) (*twin)["books"] = both(arr(*twin, "books"), arr(t, "books"), json::array(), id); else lists.push_back(t);
    } out["lists"] = lists;
    json mo = obj(mine, "opinions"), to = obj(theirs, "opinions"), wo = obj(was, "opinions"), ops = json::object(); std::set<string> all; for (auto& e : mo.items()) all.insert(e.key()); for (auto& e : to.items()) all.insert(e.key());
    for (auto& k : all) { bool m = mo.contains(k), t = to.contains(k), w = wo.contains(k); if (m && t) ops[k] = bothSaid(mo[k], to[k], w ? wo[k] : json::object()); else { const json& o = m ? mo[k] : to[k]; if (!w || !sameSaid(o, wo[k])) ops[k] = o; } } out["opinions"] = ops;
    json mw = arr(mine, "words"), tw = arr(theirs, "words"), ww = arr(was, "words"), words = json::array(); std::map<string, const json*> there, before; for (auto& w : tw) there.emplace(str(w, "id"), &w); for (auto& w : ww) before[str(w, "id")] = &w; std::set<string> here, keys; auto find = [](const std::map<string, const json*>& l, const string& id) { auto i = l.find(id); return i == l.end() ? nullptr : i->second; };
    for (auto& w : mw) { string i = str(w, "id"); here.insert(i); auto *t = find(there, i), *b = find(before, i); json o = w; if (t) { if (b && yes(*b, "known") == yes(w, "known")) o["known"] = yes(*t, "known"); } else if (b && yes(*b, "known") == yes(w, "known")) continue; words.push_back(o); keys.insert(wordKey(w)); }
    for (auto& t : tw) { string i = str(t, "id"); if (here.count(i)) continue; auto* b = find(before, i); if (b && yes(*b, "known") == yes(t, "known")) continue; if (keys.insert(wordKey(t)).second) words.push_back(t); }
    std::stable_sort(words.begin(), words.end(), [](const json& a, const json& b) { return num(a, "savedAt") > num(b, "savedAt"); }); out["words"] = words;
    std::set<string> ended; auto when = [](const json& f) { return str(f, "day") + str(of(f, "book", json()), "id"); }; json fin = arr(mine, "finished"); for (auto& f : fin) ended.insert(when(f)); for (auto& f : arr(theirs, "finished")) if (ended.insert(when(f)).second) fin.push_back(f); out["finished"] = fin;
    if (!plans.empty()) out["plans"] = plans;
    if (has(mine, "likings") && (!has(theirs, "likings") || !known || !has(was, "likings") || mine["likings"] != was["likings"])) out["likings"] = mine["likings"]; return out;
}
void Model::syncOwn(function<void()> then) {
    static bool going = false; if (!signedIn() || going || !plat->connect(false)) return; going = true; Asker w = whoNow(); json mine = own, was = of(base, "data", json::object()); int have = int(num(base, "version", 0));
    struct R { bool ok = false; int version; json all; }; later<R>([=]() mutable { AsOne one(w); R o; for (int i = 0; i < 4; i++) { Reply r = call("GET", "/own?have=" + std::to_string(have)); if (!r.ok()) return o; json a = r.j(); int v = int(num(a, "version")); json theirs = a.contains("data") && a["data"].is_object() ? a["data"] : v == have ? was : json::object();
            // Put back from a copy: what it lacks is not there because of that, not because someone took it away.
            json all = theirs.empty() ? mine : merge(mine, theirs, v < have ? json::object() : was); whole(all); if (all == theirs || (theirs.empty() && all == noOwn())) { o = {true, v, all}; return o; } Reply p = call("PUT", "/own", {{"base", v}, {"data", all}}); if (p.ok()) { o = {true, int(num(p.j(), "version")), all}; return o; } if (p.status != 409) return o; } return o; },
    [=](R o) { going = false; if (!still(w)) { syncOwn(then); return; } if (o.ok) { if (own == mine) own = o.all; else { json now = merge(own, o.all, mine); own = now; } for (auto k : {"lists", "words", "wished", "hidden", "finished"}) if (!own.contains(k)) own[k] = json::array(); if (!own.contains("opinions")) own["opinions"] = json::object(); base = {{"version", o.version}, {"data", o.all}}; save("own"); changes++; app::redraw(); if (own != o.all) onMain([=] { syncOwn(); }); } if (then) then(); });
}
// Nothing with another shape may go to the other devices: they would not understand the rest either. The iPhone app needs every one of these.
static bool whole(json& own) {
    if (!own.is_object()) own = noOwn(); json was = own; auto text = [](json& j, const char* k) { if (!j.contains(k) || !j[k].is_string()) j[k] = ""; }; auto number = [](json& j, const char* k) { if (!j.contains(k) || !j[k].is_number()) j[k] = 0; };
    auto id = [](const json& x) { return x.is_object() && !str(x, "id").empty(); };
    auto book = [=](json& b) { if (!id(b)) return false; text(b, "title"); text(b, "category"); number(b, "addedAt"); if (str(b, "format") != "pdf") b["format"] = "epub"; json a = json::array(); if (b.contains("authors") && b["authors"].is_array()) for (auto& x : b["authors"]) if (x.is_string()) a.push_back(x); b["authors"] = a; return true; };
    auto keep = [&](json& l, function<bool(json&)> ok) { if (!l.is_array()) l = json::array(); json o = json::array(); for (auto& x : l) if (ok(x)) o.push_back(x); l = o; };
    json none = noOwn(); for (auto& e : none.items()) if (!own.contains(e.key()) || own[e.key()].type_name() != string(e.value().type_name())) own[e.key()] = e.value();
    keep(own["words"], [=](json& x) { if (!id(x) || str(x, "text").empty()) return false; for (auto k : {"sentence", "bookId", "bookTitle"}) text(x, k); number(x, "savedAt"); if (!x.contains("known") || !x["known"].is_boolean()) x["known"] = false; return true; });
    keep(own["wished"], book); keep(own["hidden"], [](json& x) { return x.is_string(); }); keep(own["finished"], [=](json& x) { return x.is_object() && x.contains("book") && book(x["book"]) && !str(x, "day").empty(); });
    keep(own["lists"], [=](json& x) { if (!id(x)) return false; text(x, "name"); keep(x["books"], book); return true; });
    json ops = json::object(); for (auto& e : own["opinions"].items()) { json o = e.value(); if (!o.is_object()) continue; number(o, "stars"); text(o, "text"); if (o.contains("book") && !book(o["book"])) o.erase("book"); ops[e.key()] = o; } own["opinions"] = ops;
    if (own.contains("plans")) { json p = json::object(); if (own["plans"].is_object()) for (auto& e : own["plans"].items()) { json o = e.value(); if (!o.is_object()) continue; text(o, "until"); text(o, "since"); number(o, "from"); number(o, "set"); p[e.key()] = o; } own["plans"] = p; }
    if (own == was) return false; fprintf(stderr, "lo suyo: arreglado lo que no se entendía\n"); return true;
}
void Model::changedOwn() { whole(own); save("own"); changes++; app::redraw(); syncOwn(); }
json slim(const json& b) { json o; for (auto k : {"id", "title", "authors", "category", "series", "format", "addedAt", "year", "language", "coverV"}) if (b.contains(k)) o[k] = b[k]; return o; }
bool Model::wished(const string& id) { return byId(own["wished"], id); }
void Model::wish(const json& b, bool on) { json l = json::array(); if (on) l.push_back(slim(b)); for (auto& x : own["wished"]) if (str(x, "id") != str(b, "id")) l.push_back(x); own["wished"] = l; changedOwn(); }
void Model::say(const json& b, json o) { string id = str(b, "id"); if (o.contains("liked") && o["liked"].is_null()) o.erase("liked"); if (o.contains("liked")) o["book"] = slim(b); else o.erase("book"); if (!num(o, "stars") && str(o, "text").empty() && !o.contains("liked")) own["opinions"].erase(id); else { if (!o.contains("stars")) o["stars"] = 0; if (!o.contains("text")) o["text"] = ""; own["opinions"][id] = o; } changedOwn(); }
// ---- To finish by a day
json Model::plan(const string& id) { json p = own.is_object() ? of(of(own, "plans", json::object()), id, json::object()) : json::object(); return str(p, "until").empty() ? json::object() : p; }
void Model::setPlan(const string& id, const string& until) { /* later than the one there was, whatever the clocks say */ double had = num(of(of(own, "plans", json::object()), id, json::object()), "set"); own["plans"][id] = {{"until", until}, {"since", today()}, {"from", num(place(id), "progress")}, {"set", std::max(nowMs() + shift, int64_t(had) + 1)}}; changedOwn(); }
bool Model::hidden(const string& id) { for (auto& h : own["hidden"]) if (h == id) return true; return false; }
void Model::hide(const string& id) { if (!hidden(id)) { own["hidden"].push_back(id); changedOwn(); } }

// ---- Files and covers
string Model::file(const json& b) { return dir + "/libros/" + str(b, "id") + "." + (str(b, "format") == "pdf" ? "pdf" : "epub"); }
void Model::keep(const json& b, function<void(bool)> then) {
    // Someone waits in front of it only when it is to be read now.
    if (!then) { keepAll({b}, false); return; } if (!plat->connect(true)) { app::say(tr("No hay conexión a internet")); then(false); return; } unqueue(str(b, "id")); bring(b, then);
}
bool Model::waiting(const string& id) { return byId(queue(), id); }
void Model::keepAll(const vector<json>& books, bool told) {
    int n = 0; for (auto& b : books) { string id = str(b, "id"); if (id.empty() || has(id) || coming.count(id) || waiting(id)) continue; json k = b; k.erase("description"); queue().push_back(k); n++; } if (told) app::say(!n ? tr("Ya los tienes todos") : n == 1 ? tr("Descargando 1 libro") : tr("Descargando {} libros", {std::to_string(n)})); if (!n) return; save("conf"); changes++; app::redraw(Ink::quick); if (!plat->connect(true)) { stuck = true; app::say(tr("No hay conexión a internet")); return; } pump(true);
}
void Model::unqueue(const string& id) { json o = json::array(); for (auto& b : queue()) if (str(b, "id") != id) o.push_back(b); if (o.size() != queue().size()) { conf["cola"] = o; save("conf"); app::redraw(Ink::quick); } }
void Model::unqueueAll() { conf["cola"] = json::array(); save("conf"); for (auto& e : coming) stopped.insert(e.first); app::redraw(); }
double Model::room() { struct statvfs v; return statvfs(dir.c_str(), &v) ? -1 : double(v.f_bavail) * double(v.f_frsize); }
void Model::pump(bool again) {
    if (again) stuck = false; if (stuck || !signedIn() || !coming.empty() || queue().empty() || !plat->connect(false)) return; json b = queue()[0]; string id = str(b, "id"); if (has(id)) { unqueue(id); pump(); return; }
    if (double r = room(); r >= 0 && num(b, "sizeBytes") + 30e6 > r) { stuck = true; app::say(tr("No queda sitio para «{}»", {str(b, "title")})); return; }
    bring(b, nullptr);
}
void Model::bring(const json& b, function<void(bool)> then) {
    string id = str(b, "id"); if (coming.count(id)) return; coming[id] = 0; stopped.erase(id); string f = file(b); plat->awake(true); app::redraw(Ink::quick);
    later<Reply>([=] { int64_t last = 0; double told = -1; return call("GET", "/books/" + urlEncode(id) + "/file", json(), f, [=](double p) mutable { if (nowMs() - last > 700 && p - told > .04) { last = nowMs(); told = p; onMain([=] { if (coming.count(id)) coming[id] = p; if (!reading()) app::redraw(Ink::quick); }); } return !stopped.count(id); }); },
    [=](Reply r) { bool cancelled = stopped.erase(id); coming.erase(id); if (coming.empty()) plat->awake(false); bool final = r.ok() || cancelled || (r.status >= 400 && r.status < 500 && r.status != 401 && r.status != 408 && r.status != 429);
        if (r.ok()) { json k = b; k["keptAt"] = nowMs(); k["owner"] = num(user(), "id"); kept[id] = k; save("kept"); } else if (!cancelled) app::say(r.status == 404 ? tr("El archivo ya no está en el servidor") : r.message());
        // What the network cut waits for it to come back.
        if (final) unqueue(id); else if (waiting(id)) stuck = true; changes++; if (!reading()) app::redraw(); if (then) then(r.ok()); pump(); });
}
void Model::ended(const json& b) { if (yes(conf, "quita")) { string id = str(b, "id"); if (kept.contains(id)) drop(id); } }
void Model::byItself() {
    static int64_t last = 0; if (!signedIn() || nowMs() - last < 60000 || !plat->connect(false)) return; last = nowMs();
    // Those the person took away do not come back by themselves.
    json& gone = conf["quitados"]; if (!gone.is_array()) gone = json::array(); auto was = [&gone](const string& id) { for (auto& x : gone) if (x == id) return true; return false; };
    if (yes(conf, "trae-quiero")) { vector<json> l; for (auto& b : own["wished"]) if (!was(str(b, "id")) && !finished(b) && l.size() < 10) l.push_back(b); keepAll(l, false); }
    if (yes(conf, "trae-siguiente")) for (auto& b : kept) { Series s(str(b, "series")); if (s.number < 0 || progress(b) < .7 || finished(b)) continue; json k = b; get("/books?page=0&sort=title&status=all&q=" + urlEncode(s.name), [this, k](Reply r) { json n = nextOf(k, list(r.j().is_object() ? of(r.j(), "items", json::array()) : json::array())); if (n.is_null() || has(str(n, "id"))) return; for (auto& x : conf["quitados"]) if (x == str(n, "id")) return; keepAll({n}, false); }); break; }
}
vector<json> keptBooks() { vector<json> o; for (auto& b : me.kept) if (me.has(str(b, "id"))) o.push_back(b); return o; }
json nextOf(const json& b, const vector<json>& all) { Series k(str(b, "series")); json out; double best = 1e9; for (auto& x : all) { Series n(str(x, "series")); if (fold(n.name) == fold(k.name) && n.number > k.number && !me.finished(x) && (n.number < best || (n.number == best && str(x, "format") == "epub"))) { best = n.number; out = x; } } return out; }
void Model::drop(const string& id) { if (kept.contains(id)) { if (yes(conf, "trae-quiero") || yes(conf, "trae-siguiente")) { json& g = conf["quitados"]; if (!g.is_array()) g = json::array(); g.push_back(id); while (g.size() > 200) g.erase(g.begin()); save("conf"); } unlink(file(kept[id]).c_str()); kept.erase(id); save("kept"); changes++; app::redraw(); } }
const Pic* Model::cover(const json& b, int w, int h) {
    static std::map<string, std::optional<Pic>> all; string id = str(b, "id"), v = std::to_string(int(num(b, "coverV"))), k = id + "/" + std::to_string(w); auto i = all.find(k); if (i != all.end()) return i->second ? &*i->second : nullptr; if (id.empty()) return nullptr;
    size_t bytes = 0; for (auto& e : all) if (e.second) bytes += e.second->px.size(); if (bytes > (40u << 20)) all.clear(); all[k] = std::nullopt; string f = dir + "/portadas/" + id + "-" + v + (w > pt(140) ? "-g" : "");
    bool net = plat->connect(false); later<std::optional<Pic>>([=]() -> std::optional<Pic> { string d = readFile(f); if (d.empty() && net) { Reply r = call("GET", "/books/" + urlEncode(id) + "/cover?w=" + (w > pt(140) ? "480" : "240")); if (!r.ok()) { if (r.status == 404) writeFile(f, "no"); return std::nullopt; } d = r.body; writeFile(f, d); } if (d.size() < 10) return std::nullopt; return decode(d, w, h, true); }, [=](std::optional<Pic> p) { all[k] = p; if (p) { extern void coverCame(); coverCame(); } }); return nullptr;
}
void coverCame() { static int64_t due = 0; static bool waiting = false; due = nowMs() + 250; if (waiting) return; waiting = true; later([]() -> function<void()> { while (nowMs() < due) usleep(50000); return [] { waiting = false; app::redraw(); }; }); }

string authorsOf(const json& b) { vector<string> a; if (b.contains("authors") && b["authors"].is_array()) for (auto& x : b["authors"]) if (x.is_string()) a.push_back(x); return join(a, ", "); }
Series::Series(const string& s) : name(trim(s)) {
    static const std::regex r("^(.*?)[\\s,.:;(-]*(?:[\\s,(](?:libro|book|volumen|vol\\.?|tomo|parte|n\\.?(?:º|°|o)|núm\\.?)\\s*|\\s+|\\s*#\\s*)#?(\\d{1,2}(?:[.,]\\d)?)(?:\\s*[-/]\\s*\\d{1,2})?\\s*\\)?\\s*$", std::regex::icase), letter("[^\\x01-\\x40]"); std::smatch m;
    if (std::regex_match(name, m, r) && std::regex_search(m[1].first, m[1].second, letter)) { string n = m[2]; std::replace(n.begin(), n.end(), ',', '.'); number = atof(n.c_str()); name = trim(m[1]); return; }
    static const std::map<string, int> roman = {{"II", 2}, {"III", 3}, {"IV", 4}, {"VI", 6}, {"VII", 7}, {"VIII", 8}, {"IX", 9}}; size_t p = name.rfind(' '); if (p != string::npos) { auto k = roman.find(name.substr(p + 1)); if (k != roman.end()) { number = k->second; name = trim(name.substr(0, p)); } }
}
bool sameBook(const string& t, const vector<string>& a, const json& b) { auto k = [](string s) { string o; for (char c : fold(s)) if (isalnum((unsigned char)c) || (c & 0x80)) o += c; return o; }; string x = k(t), y = k(str(b, "title")); if (x != y && !(x.size() > 6 && y.rfind(x, 0) == 0) && !(y.size() > 6 && x.rfind(y, 0) == 0)) return false; string mine = fold(authorsOf(b)); for (auto& n : a) for (auto& w : split(fold(n), ' ')) if (w.size() > 3 && mine.find(w) != string::npos) return true; return a.empty(); }
void Model::news() {
    struct R { json req, rep, rec; bool ok = false; }; if (!signedIn() || !plat->connect(false)) return; Asker w = whoNow();
    later<R>([=] { AsOne one(w); R r; Reply a = call("GET", "/requests"), b = call("GET", "/reports"), c = call("GET", "/recommendations"); r.ok = a.ok() && b.ok() && c.ok(); r.req = a.j(); r.rep = b.j(); r.rec = c.j(); return r; }, [=](R r) { if (!r.ok || !still(w)) return; bool first = !yes(notices, "started"); json& seen = notices["seen"]; int fresh = 0;
        auto tell = [&](const string& id, const string& kind, const string& t, const string& x, const string& book, double when) { if (seen.contains(id)) return; seen[id] = true; if (first && kind != "recommendation") return; notices["list"].insert(notices["list"].begin(), json{{"id", id}, {"kind", kind}, {"title", t}, {"text", x}, {"bookId", book}, {"at", when}, {"read", false}}); fresh++; };
        for (auto& q : r.req) if (str(q, "status") != "pending") tell("p-" + str(q, "id") + str(q, "status"), "request", str(q, "status") == "done" ? tr("Ya está «{}»", {str(q, "title")}) : tr("No se pudo conseguir «{}»", {str(q, "title")}), str(q, "reply"), str(q, "bookId"), double(nowMs()));
        for (auto& q : r.rep) if (str(q, "status") != "pending") { json b = of(q, "book", json::object()); tell("a-" + str(q, "id") + str(q, "status"), "report", str(q, "status") == "done" ? tr("Resuelto: {}", {str(b, "title")}) : tr("Descartado: {}", {str(b, "title")}), str(q, "reply"), str(b, "id"), double(nowMs())); }
        for (auto& q : r.rec) { json b = of(q, "book", json::object()); tell("r-" + str(q, "id"), "recommendation", tr("{} te recomienda «{}»", {str(q, "from"), str(b, "title")}), str(q, "note"), str(b, "id"), num(q, "createdAt")); }
        notices["started"] = true; while (notices["list"].size() > 100) notices["list"].erase(notices["list"].size() - 1); save("notices"); if (fresh) app::redraw(); });
}
