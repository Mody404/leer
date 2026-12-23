/* A library with the names of the PocketBook's, to run the very file that goes on the device: reads what to do from stdin. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
enum { W = 1264, H = 1680 };
typedef struct { int width, height, scanline, depth, x1, x2, y1, y2; unsigned char* addr; } icanvas;
static unsigned char px[W * H]; static icanvas cv = {W, H, W, 8, 0, W, 0, H, px}; static void (*tm_)(void); static long long due; static int (*hd)(int, int, int); static int full, part, quick;
static long long now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000LL + t.tv_nsec / 1000000; }
void OpenScreen(void) {} int ScreenWidth(void) { return W; } int ScreenHeight(void) { return H; } icanvas* GetCanvas(void) { return &cv; } void SetPanelType(int t) { (void)t; }
void FullUpdate(void) { full++; } void PartialUpdate(int x, int y, int w, int h) { part++; (void)x; (void)y; (void)w; (void)h; } void DynamicUpdate(int x, int y, int w, int h) { quick++; (void)x; (void)y; (void)w; (void)h; }
void SetHardTimer(const char* n, void (*f)(void), int ms) { (void)n; tm_ = f; due = now() + ms; } int QueryNetwork(void) { return 0xF02; } int NetConnect(const char* n) { (void)n; return 0; } int GetFrontlightState(void) { return 30; } void SetFrontlightState(int v) { (void)v; }
const char* currentLang(void) { return "es"; } char* GetDeviceModel(void) { return "PB700"; } char* GetSoftwareVersion(void) { return "6.8"; } void CloseApp(void) { hd(22, 0, 0); printf("cerrada\n"); fflush(stdout); exit(0); }
static void run(int ms) { long long e = now() + ms; while (now() < e) { if (tm_ && now() >= due) { void (*f)(void) = tm_; tm_ = 0; f(); } usleep(3000); } }
void InkViewMain(int (*h)(int, int, int)) {
    hd = h; h(21, 0, 0); h(23, 0, 0); char b[300], c, a[200]; int x, y;
    while (fgets(b, sizeof b, stdin)) { long long t = now(); if (sscanf(b, "e %d", &x) == 1) run(x); else if (sscanf(b, "t %d %d", &x, &y) == 2) { h(30, x, y); h(29, x, y); printf("toque %lld ms\n", now() - t); run(200); } else if (sscanf(b, "k %d", &x) == 1) { h(25, x, 0); h(26, x, 0); printf("tecla %lld ms\n", now() - t); run(100); } else if (sscanf(b, "%c %199s", &c, a) == 2 && c == 'f') { FILE* f = fopen(a, "wb"); fprintf(f, "P5 %d %d 255\n", W, H); fwrite(px, 1, sizeof px, f); fclose(f); } fflush(stdout); }
    printf("pantalla: %d enteras, %d parciales, %d rápidas\n", full, part, quick); CloseApp();
}
