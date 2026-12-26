#pragma once

#include <cstdint>

// The office engines behind one C interface (bridge/src/lib.rs says what each ask does). Every app
// links one of them: word, grid or deck.
extern "C" {
struct OfficeEngine;
// kind 0: an answer (id, JSON) · 1: parts of the state that changed (JSON) · 2: a picture (its key, RGBA premultiplied)
typedef void (*OfficeHear)(void *user, int kind, uint64_t id, const char *json, const unsigned char *pixels, int w, int h);
OfficeEngine *so_new(OfficeHear hear, void *user);
void so_free(OfficeEngine *e);
void so_ask(const OfficeEngine *e, uint64_t id, const char *what, const char *json);
}
