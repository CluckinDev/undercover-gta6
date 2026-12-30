// Undercover for Windows: the native half of the mod as a VISE plugin (undercover.asi).
//
// A port of undercover/src/undercover.c, which is a PengVIn module for Linux. What it does to the game is the same:
//  * restricted areas: the game asks 0x1141C0 and 0x1523E40 whether somebody is trespassing. In the right outfit, and for
//    the player only, those questions are asked about a place outside every area;
//  * detection gauge: after the game has updated its own witnesses (0x1A8010), ours get an arc the same way.
// The scripts talk to it with VISE events instead of a file:
//    "undercover.acces"  "<n>;<mode>;<zone>,-<zone>,..."  mode 0: off, 1: listed and unknown areas open, 2: listed areas only
//    "undercover.suivis" "<n>;<handle, 32 hex digits><value, 2 hex digits>..."
// and it answers with "undercover.jauge" and "undercover.zones". GTA VI 1.0.2.1 only; anywhere else nothing is hooked.
//
// GPL-3.0-or-later, like the rest of the mod.
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <algorithm>
#include <atomic>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include "vise.h"

namespace {

constexpr char kVersion[] = "0.5.18-win1";
constexpr uint32_t kGameTimestamp = 0x6AF783D4;  // the image size differs between runners, so it is not checked

constexpr int kMax = 8;            // people with a gauge
constexpr uint32_t kSlots = 16;    // places in the game's arc
constexpr uint32_t kFree = 0xFFFFFFFF;
constexpr uint32_t kZonesHere = 16;
constexpr uint32_t kZonesKnown = 512;
constexpr double kStale = 3.0;     // s without news from the script: the game gets control back
constexpr float kGlide = 1.6f;     // per second: the gauge slides instead of jumping
constexpr float kPi = 3.14159265f;

// Functions
constexpr uint32_t kWitnessCall = 0x1A7A8C, kWitnesses = 0x1A8010, kAllowed = 0x1A8BC0, kOnScreen = 0x5360210, kPlace = 0x4DC3790,
                   kAngle = 0x1A9F70, kIsPolice = 0x52B2CB0, kTake = 0x1AC460, kShow = 0x1A9FC0, kGiveBack = 0x1ABE20, kPedOf = 0x526E340,
                   kZone = 0x1141C0, kZones = 0x1523E40, kLock = 0x4B40, kUnlock = 0x4D9DAB0, kRecord = 0x4FC0590;
// Data
constexpr uint32_t kRecordLock = 0xA945300, kArc = 0x74F8B20, kPlayer = 0xAB56E38, kPeople = 0xABB6918, kFrameTime = 0xABBEF4C;

struct Sign { uint32_t rva; uint8_t len; uint8_t code[16]; };
constexpr Sign kGaugeSigns[] = {
    {kWitnessCall, 12, {0x48, 0x89, 0xF9, 0xE8, 0x7C, 0x05, 0x00, 0x00, 0x48, 0x89, 0xF9, 0xE8}},
    {kAllowed, 12, {0x56, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x89, 0xCE, 0xE8, 0x93, 0x00, 0x00}},
    {kOnScreen, 12, {0x56, 0x48, 0x83, 0xEC, 0x50, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {kPlace, 4, {0xC5, 0xF9, 0x6F, 0x01}},
    {kAngle, 12, {0x56, 0x48, 0x83, 0xEC, 0x40, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {kIsPolice, 12, {0x56, 0x48, 0x83, 0xEC, 0x20, 0x89, 0xCE, 0xE8, 0xC4, 0x35, 0xC4, 0xFF}},
    {kTake, 12, {0x80, 0x79, 0x12, 0x00, 0x75, 0x51, 0xC5, 0xFA, 0x10, 0x41, 0x08, 0xC4}},
    {kShow, 12, {0x48, 0x83, 0xEC, 0x18, 0xC5, 0xF8, 0x29, 0x34, 0x24, 0x83, 0xFA, 0x0F}},
    {kGiveBack, 12, {0x8B, 0x02, 0x48, 0x83, 0xF8, 0x0F, 0x77, 0x30, 0x4C, 0x8D, 0x04, 0x80}},
    {kPedOf, 6, {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8}},
};
constexpr Sign kAccessSigns[] = {
    {kLock, 12, {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28}},
    {kUnlock, 6, {0x48, 0x8B, 0x01, 0xFF, 0x49, 0x10}},
    {kRecord, 12, {0x89, 0xC8, 0x25, 0x00, 0x00, 0x3E, 0x00, 0x3D, 0x00, 0x00, 0x06, 0x00}},
};
constexpr uint8_t kWitnessesStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53};
constexpr uint8_t kZoneStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x58};
constexpr uint8_t kZonesStart[] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x38};

using WitnessesFn = void (*)(uint64_t list);
using ZoneFn = uint32_t (*)(uint64_t record, uint32_t zone, uint32_t kind, uint32_t wide, const float* position);
using ZonesFn = uint32_t (*)(uint64_t record, uint32_t kind, const float* position);

const vise_host_api_v1* api = nullptr;
vise_handle_t tickHandle{}, accessEvent{}, gaugeEvent{};
uint64_t base = 0;
WitnessesFn witnessesOriginal = nullptr;
ZoneFn zoneOriginal = nullptr;
ZonesFn zonesOriginal = nullptr;
bool setupDone = false, gaugeOn = false, accessOn = false;
std::atomic<bool> stopped{false}, faulted{false};

// Script thread only
struct Followed { uint64_t handle[2]; float target, shown; };
Followed followed[kMax];
int followedCount = 0;
uint32_t accessMode = 0;
double gaugeAge = 0, accessAge = 1e9, answerTimer = 0, heartbeat = 5, noteTimer = 0, zoneSilence = 0;
char lastSeen[kMax * 33 + 1] = "";
char lastZones[kZonesHere * 9 + 1] = "?";

// Shared between the script thread and the game's threads
std::atomic<uint64_t> peds[kMax];
std::atomic<float> values[kMax];
std::atomic<uint32_t> drawn{0};       // bit i: person i has an arc on screen
std::atomic<uint32_t> access{0};      // the mode in force
std::atomic<uint32_t> answered{0}, answeredEarly{0};
std::atomic<uint32_t> here[kZonesHere];
std::atomic<uint32_t> hereCount{0};
std::atomic<uint32_t> known[kZonesKnown];  // open areas first, then closed ones
std::atomic<uint32_t> openCount{0}, knownCount{0};
std::atomic_flag gaugeBusy = ATOMIC_FLAG_INIT, zonesBusy = ATOMIC_FLAG_INIT;

// Our places in the arc, only touched inside the gauge hook
struct Arc { uint64_t ped; uint32_t slot; float angle; };
Arc arcs[kMax];
uint64_t arcSeen = 0;

alignas(16) const float elsewhere[4] = {-19000.0f, -19000.0f, 3000.0f, 0.0f};  // outside every area

vise_str_view_t sv(const char* s) { return {s, strlen(s)}; }

void log(vise_log_level_t level, const char* format, ...) {
    char text[320] = "[Undercover] ";
    const size_t used = strlen(text);
    va_list args;
    va_start(args, format);
    vsnprintf(text + used, sizeof(text) - used, format, args);
    va_end(args);
    api->log(api->ctx, level, sv(text));
}

template <class T> T read(uint64_t address) { return *reinterpret_cast<const T*>(address); }
template <class F> F fn(uint32_t rva) { return reinterpret_cast<F>(base + rva); }

// VISE does not guard detours. A bad pointer in our own code must not take the game down: the mod goes quiet instead.
int onFault() {
    faulted = true;
    access = 0;
    return EXCEPTION_EXECUTE_HANDLER;
}
bool quiet() { return stopped.load(std::memory_order_relaxed) || faulted.load(std::memory_order_relaxed); }

// Detection gauge ----------------------------------------------------------------------------------------------------

void giveBack(uint64_t arc, Arc& a) {
    if (a.slot < kSlots) fn<void (*)(uint64_t, uint32_t*)>(kGiveBack)(arc, &a.slot);
    a.slot = kFree;
    a.ped = 0;
}

// Does the game show an arc for this person already?
bool shownByGame(uint64_t list, uint64_t ped) {
    const uint64_t people = read<uint64_t>(base + kPeople), entries = read<uint64_t>(list + 0x20);
    const uint16_t count = read<uint16_t>(list + 0x28);
    if (!people || !entries) return false;
    for (uint16_t i = 0; i < count; i++) {
        const uint64_t e = read<uint64_t>(entries + 8u * i);
        if (!e || read<uint32_t>(e + 0x8C) >= kSlots) continue;
        if (read<uint64_t>(people) + uint64_t(read<uint32_t>(e + 0x20) & 0x1FFFF) * read<uint32_t>(people + 8) == ped) return true;
    }
    return false;
}

void drawArcs(uint64_t list) {
    const uint64_t player = read<uint64_t>(base + kPlayer), arc = read<uint64_t>(base + kArc);
    if (!list || !player || !arc || read<uint64_t>(list + 8) != player) return;
    if (arc != arcSeen) {  // the interface was rebuilt, our places are gone
        arcSeen = arc;
        for (Arc& a : arcs) a = {0, kFree, 0};
    }
    int allowed = -1;
    for (int i = 0; i < kMax; i++) {
        Arc& a = arcs[i];
        const uint64_t ped = peds[i].load(std::memory_order_acquire);
        const float value = values[i].load(std::memory_order_relaxed);
        if (a.ped && a.ped != ped) giveBack(arc, a);
        if (!ped || read<uint8_t>(ped + 0x30) != 3) continue;  // 3: a person
        if (allowed < 0) allowed = fn<bool (*)(uint64_t)>(kAllowed)(player);
        alignas(16) float raw[4], place[4];
        memcpy(raw, reinterpret_cast<const void*>(ped + 0x70), sizeof raw);
        if (!allowed || value <= 0 || fn<bool (*)(const float*)>(kOnScreen)(raw) || shownByGame(list, ped)) {
            giveBack(arc, a);
            continue;
        }
        memcpy(raw, reinterpret_cast<const void*>(ped + 0x70), sizeof raw);
        fn<void (*)(const float*, float*)>(kPlace)(raw, place);
        const float angle = fn<float (*)(const float*)>(kAngle)(place);
        if (!(angle >= -7 && angle <= 7)) continue;
        if (a.slot >= kSlots) {
            fn<void (*)(uint64_t, uint32_t*)>(kTake)(arc, &a.slot);
            if (a.slot >= kSlots) continue;
            a.ped = ped;
            a.angle = angle;
        } else {  // like the game: at most six radians per second, the short way round
            const float step = 6 * read<float>(base + kFrameTime);
            float delta = angle - a.angle;
            while (delta > kPi) delta -= 2 * kPi;
            while (delta < -kPi) delta += 2 * kPi;
            a.angle += delta > step ? step : delta < -step ? -step : delta;
            if (a.angle > kPi) a.angle -= 2 * kPi;
            if (a.angle < -kPi) a.angle += 2 * kPi;
        }
        const uint8_t police = fn<uint8_t (*)(uint32_t)>(kIsPolice)(read<uint32_t>(ped + 0x9C));
        fn<void (*)(uint64_t, uint32_t, uint8_t, uint8_t, float, float)>(kShow)(arc, a.slot, police, 0, value, a.angle * 57.2957764f + 90);
        drawn.fetch_or(1u << i, std::memory_order_relaxed);
    }
}

void witnessesDetour(uint64_t list) {
    witnessesOriginal(list);
    if (quiet() || gaugeBusy.test_and_set(std::memory_order_acquire)) return;
    __try {
        drawArcs(list);
    } __except (onFault()) {
    }
    gaugeBusy.clear(std::memory_order_release);
}

// Restricted areas ---------------------------------------------------------------------------------------------------

bool isOpen(uint32_t zone, uint32_t mode) {
    const uint32_t open = openCount.load(std::memory_order_acquire), all = knownCount.load(std::memory_order_acquire);
    for (uint32_t i = 0; i < all && i < kZonesKnown; i++)
        if (known[i].load(std::memory_order_relaxed) == zone) return i < open;
    return mode == 1;
}

// One table of the game: groups of 16, one state byte per entry (0x80: empty).
uint32_t collect(uint64_t table, uint32_t groupSize, uint32_t entrySize, uint32_t* out, uint32_t n) {
    const uint32_t groups = read<uint32_t>(table);
    const uint64_t data = read<uint64_t>(table + 8);
    if (data < 0x10000 || groups > 64) return n;
    for (uint32_t g = 0; g < groups; g++)
        for (uint32_t k = 0; k < 16; k++)
            if (!(read<uint8_t>(data + uint64_t(g) * groupSize + k) & 0x80) && n < kZonesHere)
                out[n++] = read<uint32_t>(data + uint64_t(g) * groupSize + 16 + k * entrySize);
    return n;
}

uint32_t zonesOf(uint64_t record, uint32_t* out) {
    uint32_t n = 0;
    fn<void (*)(uint64_t)>(kLock)(base + kRecordLock);  // re-entrant
    __try {
        n = collect(record + 0x1E0, 0x1B10, 0x1B0, out, 0);
        n = collect(record + 0x1F0, 0x390, 0x38, out, n);
    } __finally {
        fn<void (*)(uint64_t)>(kUnlock)(base + kRecordLock);
    }
    return n;
}

bool isPlayer(uint64_t record) {
    const uint64_t player = read<uint64_t>(base + kPlayer);
    return record && player >= 0x10000 && fn<uint64_t (*)(uint32_t)>(kRecord)(read<uint32_t>(player + 0x9C)) == record;
}

bool answerZone(uint64_t record, uint32_t zone) {
    const uint32_t mode = access.load(std::memory_order_acquire);
    if (!mode || !isPlayer(record) || !isOpen(zone, mode)) return false;
    answered.fetch_add(1, std::memory_order_relaxed);
    return true;
}

uint32_t zoneDetour(uint64_t record, uint32_t zone, uint32_t kind, uint32_t wide, const float* position) {
    bool ours = false;
    if (!quiet()) {
        __try {
            ours = answerZone(record, zone);
        } __except (onFault()) {
        }
    }
    return zoneOriginal(record, zone, kind, wide, ours ? elsewhere : position);
}

bool answerZones(uint64_t record) {
    if (!isPlayer(record)) return false;
    uint32_t zones[kZonesHere];
    const uint32_t n = zonesOf(record, zones);
    if (!zonesBusy.test_and_set(std::memory_order_acquire)) {
        for (uint32_t i = 0; i < n; i++) here[i].store(zones[i], std::memory_order_relaxed);
        hereCount.store(n, std::memory_order_release);
        zonesBusy.clear(std::memory_order_release);
    }
    // At a border the position is already inside while the record is still empty, and one look at that moment is enough to be
    // caught. Near a place of the outfit the answer is therefore given early; a closed area counts once it is on the record.
    const uint32_t mode = access.load(std::memory_order_acquire);
    if (!mode || (!n && mode != 1)) return false;
    for (uint32_t i = 0; i < n; i++)
        if (!isOpen(zones[i], mode)) return false;  // one closed area is enough: trespassing
    if (!n) answeredEarly.fetch_add(1, std::memory_order_relaxed);
    answered.fetch_add(1, std::memory_order_relaxed);
    return true;
}

uint32_t zonesDetour(uint64_t record, uint32_t kind, const float* position) {
    bool ours = false;
    if (!quiet()) {
        __try {
            ours = answerZones(record);
        } __except (onFault()) {
        }
    }
    return zonesOriginal(record, kind, ours ? elsewhere : position);
}

// Messages from the scripts ------------------------------------------------------------------------------------------

int digit(char c) {
    return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}

// The payload is one JSON string or a list of them (VISE cuts strings at 4 KiB). They hold no escapes; joined, they are the message.
bool message(vise_str_view_t json, char* out, size_t size) {
    size_t n = 0;
    bool inside = false;
    for (size_t i = 0; i < json.len; i++) {
        const char c = json.data[i];
        if (c == '"') inside = !inside;
        else if (inside) {
            if (c == '\\' || n + 1 >= size) return false;
            out[n++] = c;
        }
    }
    out[n] = 0;
    return n > 0 && !inside;
}

void learn(const char* list) {
    static char before[8192];
    if (strlen(list) >= sizeof before || !strcmp(before, list)) return;
    strcpy_s(before, list);
    static uint32_t fresh[kZonesKnown];
    uint32_t n = 0, open = 0;
    for (int pass = 0; pass < 2; pass++) {
        for (const char* p = before; *p && n < kZonesKnown;) {
            const bool closed = *p == '-';
            char* end;
            const uint32_t zone = strtoul(p + closed, &end, 16);
            if (end == p + closed) break;
            if (closed == (pass == 1)) fresh[n++] = zone;
            p = *end == ',' ? end + 1 : end;
        }
        if (!pass) open = n;
    }
    knownCount.store(0, std::memory_order_release);
    openCount.store(0, std::memory_order_release);
    for (uint32_t i = 0; i < n; i++) known[i].store(fresh[i], std::memory_order_relaxed);
    openCount.store(open, std::memory_order_release);
    knownCount.store(n, std::memory_order_release);
}

void VISE_CALL onAccess(void*, vise_str_view_t, vise_str_view_t payload) {
    static char text[8192];
    if (!message(payload, text, sizeof text)) return;
    const char* p = strchr(text, ';');
    if (!p) return;
    accessMode = p[1] == '1' ? 1 : p[1] == '2' ? 2 : 0;
    accessAge = accessMode ? 0 : 1e9;
    if (accessMode) learn(p[2] == ';' ? p + 3 : "");
}

void VISE_CALL onGauge(void*, vise_str_view_t, vise_str_view_t payload) {
    char text[1024];
    if (!message(payload, text, sizeof text)) return;
    const char* p = strchr(text, ';');
    if (!p) return;
    p++;
    Followed fresh[kMax];
    int n = 0;
    while (n < kMax) {
        uint8_t bytes[17];
        int i = 0;
        for (; i < 17 && digit(p[2 * i]) >= 0 && digit(p[2 * i + 1]) >= 0; i++) bytes[i] = uint8_t(digit(p[2 * i]) << 4 | digit(p[2 * i + 1]));
        if (i < 17) break;
        p += 34;
        Followed& f = fresh[n++];
        memcpy(f.handle, bytes, 16);
        f.target = bytes[16] >= 100 ? 1.0f : bytes[16] / 100.0f;
        f.shown = 0;
        for (int j = 0; j < followedCount; j++)
            if (!memcmp(followed[j].handle, f.handle, 16)) f.shown = followed[j].shown;
    }
    memcpy(followed, fresh, n * sizeof *fresh);
    followedCount = n;
    gaugeAge = 0;
}

// Messages to the scripts, delivered on the next tick
void tell(const char* name, const char* json) { api->emit_event(api->ctx, sv(name), sv(json), VISE_EVENT_EMIT_DEFERRED | VISE_EVENT_EMIT_EXCLUDE_SELF); }

void tellZones(double dt) {
    char ids[sizeof lastZones] = "", json[256];
    const uint32_t n = std::min(hereCount.load(std::memory_order_acquire), kZonesHere);
    size_t used = 0;
    for (uint32_t i = 0; i < n; i++) used += snprintf(ids + used, sizeof(ids) - used, "%08X,", here[i].load(std::memory_order_relaxed));
    zoneSilence += dt;
    if (!strcmp(ids, lastZones) && zoneSilence < 3) return;  // repeated now and then, in case the script was reloaded
    strcpy_s(lastZones, ids);
    zoneSilence = 0;
    snprintf(json, sizeof json, "{\"ids\":\"%s\"}", ids);
    tell("undercover.zones", json);
}

void tellGauge() {
    char seen[sizeof lastSeen] = "";
    const uint32_t bits = drawn.exchange(0, std::memory_order_acq_rel);
    size_t used = 0;
    for (int i = 0; i < followedCount; i++) {
        if (!(bits >> i & 1)) continue;
        uint8_t bytes[16];
        memcpy(bytes, followed[i].handle, sizeof bytes);
        for (const uint8_t b : bytes) used += snprintf(seen + used, sizeof(seen) - used, "%02x", b);
        seen[used++] = ',';
        seen[used] = 0;
    }
    if (!strcmp(seen, lastSeen) && heartbeat < 5) return;
    strcpy_s(lastSeen, seen);
    heartbeat = 0;
    char json[512];
    snprintf(json, sizeof json, "{\"branche\":%s,\"direct\":true,\"vus\":\"%s\"}", gaugeOn && !faulted ? "true" : "false", seen);
    tell("undercover.jauge", json);
}

// Setup and tick -----------------------------------------------------------------------------------------------------

template <size_t N> bool matches(const Sign (&signs)[N], const char* part) {
    for (const Sign& s : signs)
        if (memcmp(reinterpret_cast<const void*>(base + s.rva), s.code, s.len)) {
            log(VISE_LOG_WARN, "%s off: the game's code at 0x%X is not the expected one", part, s.rva);
            return false;
        }
    return true;
}

template <class F, size_t N> bool hook(uint32_t rva, F detour, F* original, const uint8_t (&expected)[N], const char* part) {
    vise_hook_desc_v1 d{};
    d.size = sizeof d;
    d.target_rva = rva;
    d.detour = reinterpret_cast<void*>(detour);
    d.original = reinterpret_cast<void**>(original);
    d.expected = expected;
    d.expected_len = N;
    vise_handle_t handle{};
    vise_status_t s = VISE_ERR_UNAVAILABLE;
    for (int i = 0; i < 5 && s == VISE_ERR_UNAVAILABLE; i++) {  // "could not be written just now, retry"
        if (i) Sleep(2);
        s = api->register_hook(api->ctx, &d, &handle);
    }
    if (s != VISE_OK) log(VISE_LOG_WARN, "%s: hook at 0x%X refused (status %d)", part, rva, int(s));
    return s == VISE_OK;
}

// False as long as VISE has not found the game yet.
bool setup() {
    vise_target_image_info_v1 image{};
    image.size = sizeof image;
    if (api->target_image(api->ctx, &image) != VISE_OK || !image.base_address) return false;
    if (image.coff_timestamp != kGameTimestamp) {
        log(VISE_LOG_WARN, "off: this is not GTA VI 1.0.2.1 (0x%X)", image.coff_timestamp);
        return true;
    }
    base = image.base_address;
    for (Arc& a : arcs) a = {0, kFree, 0};
    if (matches(kAccessSigns, "restricted areas")) {
        // Both questions or none: with only one answered, the game would still see an intruder.
        accessOn = hook(kZones, zonesDetour, &zonesOriginal, kZonesStart, "restricted areas") &&
                   hook(kZone, zoneDetour, &zoneOriginal, kZoneStart, "restricted areas");
    }
    if (matches(kGaugeSigns, "gauge")) gaugeOn = hook(kWitnesses, witnessesDetour, &witnessesOriginal, kWitnessesStart, "gauge");
    log(VISE_LOG_INFO, "restricted areas: %s, gauge: %s", accessOn ? "ready" : "off", gaugeOn ? "ready" : "off");
    return true;
}

void updatePeds(bool playerReady, double dt) {
    if (!playerReady || gaugeAge > kStale) followedCount = 0;
    for (int i = 0; i < kMax; i++) {
        uint64_t ped = 0;
        if (i < followedCount) {
            Followed& f = followed[i];
            alignas(16) uint64_t handle[2] = {f.handle[0], f.handle[1]};
            ped = fn<uint64_t (*)(const uint64_t*)>(kPedOf)(handle);
            const float step = kGlide * float(dt), delta = f.target - f.shown;
            f.shown += delta > step ? step : delta < -step ? -step : delta;
            values[i].store(f.shown, std::memory_order_relaxed);
        }
        peds[i].store(ped, std::memory_order_release);
    }
}

void VISE_CALL tick(void*, double dt) {
    if (stopped) return;
    if (!setupDone && !(setupDone = setup())) return;
    if (!base) return;
    static bool faultTold = false;
    if (faulted && !faultTold) {
        faultTold = true;
        log(VISE_LOG_ERROR, "%s", "switched off after an error in its own code, the game goes on without it");
    }
    gaugeAge += dt;
    accessAge += dt;
    answerTimer += dt;
    heartbeat += dt;
    const bool playerReady = read<uint64_t>(base + kPlayer) >= 0x10000;
    const uint32_t now = accessOn && playerReady && !faulted && accessAge < kStale ? accessMode : 0;
    const uint32_t before = access.exchange(now, std::memory_order_acq_rel);
    if (!now != !before) log(VISE_LOG_INFO, "restricted areas: %s", now ? "the outfit counts" : "the outfit no longer counts");
    if (accessOn) tellZones(dt);
    if ((noteTimer += dt) >= 5) {
        noteTimer = 0;
        const uint32_t n = answered.exchange(0), early = answeredEarly.exchange(0);
        static bool told = false;  // once per outfit, not every five seconds
        if (!now) told = false;
        else if (n && !told) {
            told = true;
            log(VISE_LOG_INFO, "restricted areas: answered %u questions of the game in 5 s, %u of them at a border", n, early);
        }
    }
    if (gaugeOn && !faulted) updatePeds(playerReady, dt);
    if (answerTimer < 0.4) return;
    answerTimer = 0;
    tellGauge();
}

}  // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    if (!host || !info || host->abi_major != 1 || host->abi_minor < 6 ||
        host->size < offsetof(vise_host_api_v1, unregister_hook) + sizeof(host->unregister_hook))
        return VISE_ERR_ABI_MISMATCH;
    api = host;
    info->size = sizeof(*info);
    info->abi_major = 1;
    info->abi_minor = 6;
    info->name = sv("Undercover");
    info->version = sv(kVersion);
    info->author = sv("CluckinDev");
    int32_t hooks = 0;
    host->query_capability(host->ctx, sv("hooks"), &hooks);
    if (!hooks) {
        log(VISE_LOG_WARN, "%s", "off: this VISE cannot hook the game, update VISE");
        return VISE_ERR_NOT_SUPPORTED;
    }
    vise_status_t s = host->subscribe_event(host->ctx, sv("undercover.acces"), onAccess, nullptr, &accessEvent);
    if (s == VISE_OK) s = host->subscribe_event(host->ctx, sv("undercover.suivis"), onGauge, nullptr, &gaugeEvent);
    if (s != VISE_OK) return s;
    log(VISE_LOG_INFO, "native part %s loaded", kVersion);
    setupDone = setup();  // hooks stop every thread for a moment: better now than while playing
    return host->register_tick(host->ctx, tick, nullptr, &tickHandle);
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1*) {
    // VISE has removed the hooks by now, but a game thread may still be inside one: only go quiet.
    stopped = true;
    access = 0;
    for (auto& p : peds) p = 0;
}
