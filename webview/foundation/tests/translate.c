#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

typedef struct {
    uint64_t next, end, single_until;
} Translation;

typedef struct {
    char text[3][16];
    uint64_t count;
    char request[48], applied[128];
    bool done;
} Fixture;

extern bool fotone_webview_load_translation(uintptr_t, const fdn_string *);
extern void fotone_webview_translate_next(uintptr_t, Translation *);
extern void fotone_webview_translated(uintptr_t, Translation *, const fdn_string *, bool);

static void store(char *out, size_t capacity, const fdn_string *value)
{
    size_t length = value->length < capacity ? value->length : capacity - 1;
    memcpy(out, value->data, length);
    out[length] = 0;
}

void fotone_translate_add_text(uintptr_t handle, const fdn_string *value)
{
    Fixture *fixture = (Fixture *) handle;
    if (fixture->count < 3)
        store(fixture->text[fixture->count++], sizeof(*fixture->text), value);
}

uint64_t fotone_translate_text_count(uintptr_t handle)
{
    return ((Fixture *) handle)->count;
}

fdn_string fotone_translate_source_text(uintptr_t handle, uint64_t index)
{
    const char *value = ((Fixture *) handle)->text[index];
    return (fdn_string){ value, strlen(value), 0 };
}

void fotone_translate_request(uintptr_t handle, const fdn_string *value)
{
    Fixture *fixture = (Fixture *) handle;
    store(fixture->request, sizeof(fixture->request), value);
}

void fotone_translate_apply(uintptr_t handle, const fdn_string *value)
{
    Fixture *fixture = (Fixture *) handle;
    store(fixture->applied, sizeof(fixture->applied), value);
}

void fotone_translate_drop(uintptr_t handle)
{
    ((Fixture *) handle)->done = true;
}

bool fotone_translate_test_sequence(void)
{
    Fixture fixture = { 0 };
    Translation state = { 0 };
    const uintptr_t job = (uintptr_t) &fixture;
    fdn_string input = { "[\"one\",\"two\"]", 13, 0 };
    fdn_string bad = { "mismatch", 8, 0 };
    fdn_string translated = { " uno\n  uno ", 11, 0 };
    if (!fotone_webview_load_translation(job, &input))
        return false;
    fotone_webview_translate_next(job, &state);
    if (strcmp(fixture.request, "one\ntwo") || state.end != 2)
        return false;
    fotone_webview_translated(job, &state, &bad, true);
    if (strcmp(fixture.request, "one") || state.end != 1
        || state.single_until != 2 || fixture.applied[0])
        return false;
    fotone_webview_translated(job, &state, &translated, true);
    if (strcmp(fixture.request, "two")
        || strcmp(fixture.applied, "[[0,\"one\",\" uno\\n  uno \"]]"))
        return false;
    fotone_webview_translated(job, &state, &bad, false);
    return fixture.done && state.next == 2;
}
