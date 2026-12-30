// Offline tests for undercover.asi: a fake VISE host and a fake game image. Never starts or touches the game.
// test.exe <undercover.asi> [game_scarlett_master.exe]   the second argument (read only) checks the hooks against the real code
#include <windows.h>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <string>
#include <vector>
#include "vise.h"

static int failures = 0;
#define CHECK(x) ((x) ? void() : (++failures, void(printf("FAILED line %d: %s\n", __LINE__, #x))))

struct Bytes { uint32_t rva; std::vector<uint8_t> code; };
static const std::vector<Bytes> signs = {
    {0x1A7A8C, {0x48, 0x89, 0xF9, 0xE8, 0x7C, 0x05, 0, 0, 0x48, 0x89, 0xF9, 0xE8}},
    {0x1A8010, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53}},
    {0x1A8BC0, {0x56, 0x48, 0x83, 0xEC, 0x30, 0x48, 0x89, 0xCE, 0xE8, 0x93, 0, 0}},
    {0x5360210, {0x56, 0x48, 0x83, 0xEC, 0x50, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {0x4DC3790, {0xC5, 0xF9, 0x6F, 0x01}},
    {0x1A9F70, {0x56, 0x48, 0x83, 0xEC, 0x40, 0xC5, 0xF8, 0x28, 0x01, 0x48, 0x8D, 0x74}},
    {0x52B2CB0, {0x56, 0x48, 0x83, 0xEC, 0x20, 0x89, 0xCE, 0xE8, 0xC4, 0x35, 0xC4, 0xFF}},
    {0x1AC460, {0x80, 0x79, 0x12, 0, 0x75, 0x51, 0xC5, 0xFA, 0x10, 0x41, 0x08, 0xC4}},
    {0x1A9FC0, {0x48, 0x83, 0xEC, 0x18, 0xC5, 0xF8, 0x29, 0x34, 0x24, 0x83, 0xFA, 0x0F}},
    {0x1ABE20, {0x8B, 0x02, 0x48, 0x83, 0xF8, 0x0F, 0x77, 0x30, 0x4C, 0x8D, 0x04, 0x80}},
    {0x526E340, {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8}},
    {0x4B40, {0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28}},
    {0x4D9DAB0, {0x48, 0x8B, 0x01, 0xFF, 0x49, 0x10}},
    {0x4FC0590, {0x89, 0xC8, 0x25, 0, 0, 0x3E, 0, 0x3D, 0, 0, 0x06, 0}},
    {0x1141C0, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x58}},
    {0x1523E40, {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x38}},
};
constexpr size_t kImage = 0xB06D000;
static uint8_t* image;
static uint32_t stamp = 0x6AF783D4;

// The fake game ----------------------------------------------------------------
alignas(16) static uint8_t player[0x200], ped[0x200], otherRecord[0x400], playerRecord[0x400];
alignas(16) static float asked[4];
static const float* gotPosition;
static int locks, shows, returns, witnessRuns;
static bool allowed = true, onScreen = false, pedThere = true;
static float shownValue, shownAngle, angleNow = 1.0f;
static uint32_t shownSlot, shownPolice;
static uint32_t gZone(uint64_t, uint32_t zone, uint32_t kind, uint32_t wide, const float* p) { gotPosition = p; return zone ^ kind ^ wide; }
static uint32_t gZones(uint64_t, uint32_t kind, const float* p) { gotPosition = p; return kind + 7; }
static void gWitnesses(uint64_t) { ++witnessRuns; }
static bool gAllowed(uint64_t) { return allowed; }
static bool gOnScreen(const float*) { return onScreen; }
static void gPlace(const float* a, float* b) { memcpy(b, a, 16); }
static float gAngle(const float*) { return angleNow; }
static uint8_t gPolice(uint32_t i) { return i == 77; }
static void gTake(uint64_t, uint32_t* s) { *s = 5; }
static void gShow(uint64_t, uint32_t s, uint8_t p, uint8_t, float v, float a) { ++shows, shownSlot = s, shownPolice = p, shownValue = v, shownAngle = a; }
static void gGiveBack(uint64_t, uint32_t* s) { ++returns; *s = ~0u; }
static uint64_t gPedOf(const uint64_t* h) { return pedThere && h[0] == 0x0706050403020100 && h[1] == 0x0F0E0D0C0B0A0908 ? uint64_t(ped) : 0; }
static void gLock(uint64_t) { ++locks; }
static void gUnlock(uint64_t) { --locks; }
static uint64_t gRecord(uint32_t i) { return i == 42 ? uint64_t(playerRecord) : uint64_t(otherRecord); }
template <class T> static void put(uint64_t at, T v) { memcpy(reinterpret_cast<void*>(at), &v, sizeof v); }
template <class T> static void global(uint32_t rva, T v) { put(uint64_t(image) + rva, v); }
static void jumpTo(uint32_t rva, const void* f) {  // mov rax, f; jmp rax
    uint8_t c[12] = {0x48, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xE0};
    memcpy(c + 2, &f, 8);
    memcpy(image + rva, c, 12);
}

// The fake host ----------------------------------------------------------------
struct Hook { void* detour; };
static std::map<uint64_t, Hook> hooks;
static std::map<std::string, vise_event_fn> events;
static std::map<std::string, std::string> told;
static vise_tick_fn tick;
static vise_status_t hookAnswer = VISE_OK;
static bool found = true;
static void VISE_CALL hLog(void*, vise_log_level_t, vise_str_view_t m) { printf("  %.*s\n", int(m.len), m.data); }
static vise_status_t VISE_CALL hTick(void*, vise_tick_fn f, void*, vise_handle_t* h) { tick = f; *h = {1, 1}; return VISE_OK; }
static vise_status_t VISE_CALL hCapability(void*, vise_str_view_t, int32_t* p) { *p = 1; return VISE_OK; }
static vise_status_t VISE_CALL hImage(void*, vise_target_image_info_v1* i) {
    if (!found) return VISE_ERR_UNAVAILABLE;
    i->base_address = uint64_t(image), i->image_size = kImage + 0x6000, i->coff_timestamp = stamp;  // another size, as in native runners
    return VISE_OK;
}
static vise_status_t VISE_CALL hSubscribe(void*, vise_str_view_t n, vise_event_fn f, void*, vise_handle_t* h) { events[std::string(n.data, n.len)] = f; *h = {1, 1}; return VISE_OK; }
static vise_status_t VISE_CALL hEmit(void*, vise_str_view_t n, vise_str_view_t p, uint32_t) { told[std::string(n.data, n.len)] = std::string(p.data, p.len); return VISE_OK; }
static vise_status_t VISE_CALL hHook(void*, const vise_hook_desc_v1* d, vise_handle_t* h) {
    if (d->size != sizeof *d || d->flags || d->reserved || d->target_rva % 16 || d->expected_len > VISE_HOOK_MAX_EXPECTED_BYTES) return VISE_ERR_INVALID_ARG;
    if (memcmp(image + d->target_rva, d->expected, d->expected_len)) return VISE_ERR_NOT_FOUND;
    if (hookAnswer != VISE_OK) return hookAnswer;
    hooks[d->target_rva] = {d->detour};
    *d->original = d->target_rva == 0x1141C0 ? (void*)gZone : d->target_rva == 0x1523E40 ? (void*)gZones : (void*)gWitnesses;
    *h = {1, 1};
    return VISE_OK;
}

static std::wstring plugin;
static int copies = 0;
static HMODULE module;
static vise_status_t load() {  // every load is a fresh copy, so its globals start clean
    hooks.clear(), events.clear(), told.clear(), tick = nullptr;
    const std::wstring copy = plugin + L".test" + std::to_wstring(copies++) + L".dll";
    CopyFileW(plugin.c_str(), copy.c_str(), FALSE);
    module = LoadLibraryW(copy.c_str());
    if (!module) { printf("cannot load the plugin (%lu)\n", GetLastError()); exit(1); }
    static vise_host_api_v1 host;
    host = {};
    host.size = sizeof host, host.abi_major = 1, host.abi_minor = 10;
    host.log = hLog, host.register_tick = hTick, host.query_capability = hCapability, host.target_image = hImage;
    host.subscribe_event = hSubscribe, host.emit_event = hEmit, host.register_hook = hHook;
    static vise_plugin_info_v1 info;
    return reinterpret_cast<vise_plugin_entry_fn>(GetProcAddress(module, "vise_plugin_init"))(&host, &info);
}
static void send(const char* name, const std::string& json) { events[name](nullptr, {name, strlen(name)}, {json.data(), json.size()}); }
static void writeSigns() { for (const Bytes& b : signs) memcpy(image + b.rva, b.code.data(), b.code.size()); }
static void writeGame() {
    jumpTo(0x1A8BC0, gAllowed), jumpTo(0x5360210, gOnScreen), jumpTo(0x4DC3790, gPlace), jumpTo(0x1A9F70, gAngle), jumpTo(0x52B2CB0, gPolice);
    jumpTo(0x1AC460, gTake), jumpTo(0x1A9FC0, gShow), jumpTo(0x1ABE20, gGiveBack), jumpTo(0x526E340, gPedOf), jumpTo(0x4B40, gLock);
    jumpTo(0x4D9DAB0, gUnlock), jumpTo(0x4FC0590, gRecord);
}
static uint32_t zone(const void* record, uint32_t z) {
    gotPosition = nullptr;
    return reinterpret_cast<decltype(&gZone)>(hooks[0x1141C0].detour)(uint64_t(record), z, 0x10, 0x20, asked);
}
static uint32_t zones(const void* record) {
    gotPosition = nullptr;
    return reinterpret_cast<decltype(&gZones)>(hooks[0x1523E40].detour)(uint64_t(record), 1, asked);
}
static bool moved() { return gotPosition && gotPosition != asked && gotPosition[0] == -19000.0f && uint64_t(gotPosition) % 16 == 0; }
static bool kept() { return gotPosition == asked; }

static void restricted() {
    printf("restricted areas\n");
    global(0xAB56E38, uint64_t(player));
    put(uint64_t(player) + 0x9C, uint32_t(42));
    tick(nullptr, 0.016);
    CHECK(zone(playerRecord, 0xAAAA0001) == (0xAAAA0001 ^ 0x30) && kept());  // no outfit: nothing changes, answer passed on
    send("undercover.acces", R"(["1;1;AAAA00","01,-BBBB0002"])");             // cut in two in the middle of a number
    tick(nullptr, 0.016);
    zone(playerRecord, 0xAAAA0001); CHECK(moved());
    zone(playerRecord, 0xBBBB0002); CHECK(kept());
    zone(playerRecord, 0xCCCC0003); CHECK(moved());   // unknown area near a place of the outfit
    zone(otherRecord, 0xAAAA0001); CHECK(kept());     // never for anybody else
    send("undercover.acces", R"("2;2;AAAA0001,-BBBB0002")");
    tick(nullptr, 0.016);
    zone(playerRecord, 0xCCCC0003); CHECK(kept());
    zone(playerRecord, 0xAAAA0001); CHECK(moved());

    static uint8_t t1[0x1B10], t2[0x390];
    memset(t1, 0x80, 16), memset(t2, 0x80, 16);
    put(uint64_t(playerRecord) + 0x1E0, uint32_t(1)), put(uint64_t(playerRecord) + 0x1E8, uint64_t(t1));
    put(uint64_t(playerRecord) + 0x1F0, uint32_t(1)), put(uint64_t(playerRecord) + 0x1F8, uint64_t(t2));
    CHECK(zones(playerRecord) == 8 && kept());        // mode 2, no area on the record
    send("undercover.acces", R"("3;1;AAAA0001,-BBBB0002")");
    tick(nullptr, 0.016);
    zones(playerRecord); CHECK(moved());              // mode 1, at the border
    t1[3] = 1, put(uint64_t(t1) + 16 + 3 * 0x1B0, uint32_t(0xAAAA0001));
    zones(playerRecord); CHECK(moved());
    t2[15] = 1, put(uint64_t(t2) + 16 + 15 * 0x38, uint32_t(0xBBBB0002));
    zones(playerRecord); CHECK(kept());               // one closed area is enough
    zones(otherRecord); CHECK(kept());
    CHECK(locks == 0);
    tick(nullptr, 0.016);
    CHECK(told["undercover.zones"] == R"({"ids":"AAAA0001,BBBB0002,"})");
    for (int i = 0; i < 200; i++) tick(nullptr, 0.016);  // 3.2 s without news
    zone(playerRecord, 0xAAAA0001); CHECK(kept());
    send("undercover.acces", R"("4;1;AAAA0001")"), tick(nullptr, 0.016);
    zone(playerRecord, 0xAAAA0001); CHECK(moved());
    send("undercover.acces", R"("5;0")"), tick(nullptr, 0.016);
    zone(playerRecord, 0xAAAA0001); CHECK(kept());
    for (const char* bad : {"", "\"", "\"6\"", "\"\\\\;1;\"", "null", "[]", "\"7;1;xyz\""}) send("undercover.acces", bad), tick(nullptr, 0.016);
    send("undercover.acces", R"("8;0")"), tick(nullptr, 0.016);
}

static void gauge() {
    printf("gauge\n");
    static uint8_t list[0x40], people[0x10], entry[0x100];
    static uint64_t entries[1];
    static uint8_t arc[0x200];
    put(uint64_t(list) + 8, uint64_t(player));
    entries[0] = uint64_t(entry);
    put(uint64_t(list) + 0x20, uint64_t(entries)), put(uint64_t(list) + 0x28, uint16_t(1));
    put(uint64_t(people), uint64_t(ped) - 3 * 0x100), put(uint64_t(people) + 8, uint32_t(0x100));
    put(uint64_t(entry) + 0x20, uint32_t(3)), put(uint64_t(entry) + 0x8C, ~0u);
    ped[0x30] = 3, put(uint64_t(ped) + 0x9C, uint32_t(77));
    global(0x74F8B20, uint64_t(arc)), global(0xABB6918, uint64_t(people)), global(0xABBEF4C, 0.016f);
    const auto witnesses = [&] { reinterpret_cast<decltype(&gWitnesses)>(hooks[0x1A8010].detour)(uint64_t(list)); };
    witnesses(); CHECK(witnessRuns == 1 && shows == 0);
    send("undercover.suivis", R"(["1;000102030405060708090a0b0c0d0e0f32"])");  // 0x32: half full
    tick(nullptr, 0.1);
    witnesses();
    CHECK(shows == 1 && shownSlot == 5 && shownPolice == 1 && fabsf(shownValue - 0.16f) < 1e-3f && fabsf(shownAngle - (57.29578f + 90)) < 0.01f);
    angleNow = 2.0f;
    for (int i = 0; i < 5; i++) tick(nullptr, 0.1);
    witnesses();
    CHECK(fabsf(shownValue - 0.5f) < 1e-3f && fabsf(shownAngle - (1.096f * 57.29578f + 90)) < 0.01f);
    for (int i = 0; i < 5; i++) tick(nullptr, 0.1);
    CHECK(told["undercover.jauge"] == R"({"branche":true,"direct":true,"vus":"000102030405060708090a0b0c0d0e0f,"})");
    put(uint64_t(entry) + 0x8C, uint32_t(2)); shows = 0;  // the game shows this person itself
    witnesses(); CHECK(shows == 0 && returns == 1);
    put(uint64_t(entry) + 0x8C, ~0u);
    witnesses(); CHECK(shows == 1);
    onScreen = true; witnesses(); CHECK(shows == 1 && returns == 2); onScreen = false;
    witnesses(); CHECK(shows == 2);
    pedThere = false; tick(nullptr, 0.016); witnesses(); CHECK(shows == 2 && returns == 3); pedThere = true;  // the person is gone
    tick(nullptr, 0.016); witnesses(); CHECK(shows == 3);
    for (int i = 0; i < 40; i++) tick(nullptr, 0.1);     // no news from the script
    witnesses(); CHECK(shows == 3 && returns == 4);
}

static void fault() {
    printf("bad pointer in the game's data\n");
    send("undercover.acces", R"("9;1;AAAA0001")"), tick(nullptr, 0.016);
    put(uint64_t(playerRecord) + 0x1E8, uint64_t(0x123450000));
    CHECK(zones(playerRecord) == 8 && kept() && locks == 0);  // the game still gets its answer, the lock is released
    zone(playerRecord, 0xAAAA0001); CHECK(kept());
    const int runs = witnessRuns;
    reinterpret_cast<decltype(&gWitnesses)>(hooks[0x1A8010].detour)(0);
    CHECK(witnessRuns == runs + 1);
    tick(nullptr, 0.016);
    reinterpret_cast<vise_plugin_shutdown_fn>(GetProcAddress(module, "vise_plugin_shutdown"))(nullptr);
    tick(nullptr, 0.016);
}

static void realGame(const char* path) {
    printf("the real game's code (read only)\n");
    std::ifstream f(path, std::ios::binary);
    std::vector<char> h(0x1000);
    f.read(h.data(), h.size());
    if (!f) { printf("cannot read it\n"); ++failures; return; }
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(h.data() + reinterpret_cast<const IMAGE_DOS_HEADER*>(h.data())->e_lfanew);
    const IMAGE_SECTION_HEADER* s = IMAGE_FIRST_SECTION(nt);
    stamp = nt->FileHeader.TimeDateStamp;
    f.seekg(s->PointerToRawData);
    f.read(reinterpret_cast<char*>(image) + s->VirtualAddress, s->SizeOfRawData);
    CHECK(load() == VISE_OK && hooks.size() == 3);
}

int main(int argc, char** argv) {
    if (argc < 2) return 2;
    setvbuf(stdout, nullptr, _IONBF, 0);
    wchar_t full[MAX_PATH];
    GetFullPathNameW(std::wstring(argv[1], argv[1] + strlen(argv[1])).c_str(), MAX_PATH, full, nullptr);
    plugin = full;
    image = static_cast<uint8_t*>(VirtualAlloc(nullptr, kImage, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE));
    if (!image) return 2;
    writeSigns();

    printf("another game version\n");
    stamp = 1;
    CHECK(load() == VISE_OK && hooks.empty());
    tick(nullptr, 0.016);
    stamp = 0x6AF783D4;

    printf("changed code\n");
    image[0x4FC0590] ^= 1;
    CHECK(load() == VISE_OK && hooks.size() == 1 && hooks.count(0x1A8010));
    image[0x4FC0590] ^= 1;
    image[0x1A9FC0] ^= 1;
    CHECK(load() == VISE_OK && hooks.size() == 2 && !hooks.count(0x1A8010));
    image[0x1A9FC0] ^= 1;

    printf("hooks taken by another plugin\n");
    hookAnswer = VISE_ERR_ALREADY_REGISTERED;
    CHECK(load() == VISE_OK && hooks.empty());
    for (int i = 0; i < 40; i++) tick(nullptr, 0.016);
    CHECK(told["undercover.jauge"].find("\"branche\":false") != std::string::npos);
    hookAnswer = VISE_OK;

    printf("game found late\n");
    found = false;
    CHECK(load() == VISE_OK && hooks.empty());
    tick(nullptr, 0.016);
    found = true;
    tick(nullptr, 0.016);
    CHECK(hooks.size() == 3);

    writeGame();
    restricted();
    gauge();
    fault();
    if (argc > 2) realGame(argv[2]);
    printf(failures ? "%d FAILED\n" : "ALL OK\n", failures);
    return failures != 0;
}
