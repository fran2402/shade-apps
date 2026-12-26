#pragma once

// LightCraft's engine behind a C interface (engine/src/lib.rs says what each ask does).
extern "C" {
struct ShadeEngine;
typedef void (*ShadeHear)(void *user, int kind, const char *json, const unsigned char *pixels, int w, int h);
ShadeEngine *sd_new(ShadeHear hear, void *user);
void sd_free(ShadeEngine *e);
void sd_ask(const ShadeEngine *e, const char *what, const char *a, const char *b, double x, double y);
unsigned char *sd_thumb(const char *path, const char *edits, int edge, int *w, int *h);
void sd_thumb_free(unsigned char *p, int w, int h);
}
