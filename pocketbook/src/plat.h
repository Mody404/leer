#pragma once
#include "base.h"
/// What the app asks of the device. One of these is the PocketBook, the other a window that is not there, for the tests.
enum class Ink { quick, page, full }; // black and white and at once; greys; greys and without leftovers
enum class Key { prev, next, menu, back, home };
struct Plat {
    int w = 0, h = 0;
    double dpi = 300;
    virtual ~Plat() {}
    virtual void show(const uint8_t* grey, int x, int y, int w, int h, Ink how) = 0;
    virtual bool connect(bool ask) = 0;
    virtual int battery() { return 100; }
    virtual int light() { return -1; } // 0...100, or -1 without one
    virtual void setLight(int) {}
    virtual int warmth() { return -1; }
    virtual void setWarmth(int) {}
    virtual void quit() = 0;
    virtual string language() { return "es"; }
    virtual string model() { return "PocketBook"; }
    /// Where the app may keep things, and where books are seen by the device too.
    virtual string home() = 0;
    virtual void awake(bool) {}
    /// 0 upright, 1 on one side, 2 on the other. `w` and `h` change with it.
    virtual void turnScreen(int) {}
    /// Where people find the files the app writes for them, once joined to a computer.
    virtual string shared() { return home() + "/copias"; }
};
extern Plat* plat;
// What the device tells the app.
void appStart(); void appPaint(); void appKey(Key k, bool held); void appDown(int x, int y); void appMove(int x, int y); void appUp(int x, int y); void appHold(int x, int y); void appTick(); void appLeave(); void appReturn();
