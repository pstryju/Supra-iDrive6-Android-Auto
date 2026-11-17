// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// EXPERIMENTAL: a separate native main-menu entry, not a fake CarPlay connection.
// Profile derived from the user's HmiMain3D dump; see HOME-SHORTCUT.md.
#include "home_shortcut.hpp"
#include "home_visibility.hpp"
#include "home_selection.hpp"
#include "../src/nbt_paths.hpp"
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <dlfcn.h>
#include <pthread.h>
#include <sys/stat.h>
#include <new>
#ifndef RTLD_DEFAULT
#define RTLD_DEFAULT ((void*)-2)
#endif

namespace nbt { namespace home {
#ifdef __QNX__
extern "C" void nbtAadHomePinAnchor() {}
namespace {
const char* const kEnable = "home-shortcut.enable";
const char* const kProbe = "/dev/shmem/nbt-aad-home-probe";
const char* const kExecutable = "/opt/hmi/ID5/bin/HmiMain3D";
const char* const kText = "/opt/hmi/ID5/data/ro/Plugins/NbtAad/home-label.txt";
const char* const kIcon = "/opt/hmi/ID5/data/ro/Plugins/NbtAad/home-icon.png";
const uintptr_t kCtor = 0x003364b0u;
const uintptr_t kEntryVtable = 0x02c10a58u;
const uintptr_t kApplicationVtableSymbol = 0x03939ce8u;
const unsigned kFocus = 0x7ab1; // independent of Media/Radio entry 0x7ff0
enum { kEntryBytes = 0x9c, kEntrySlots = 60 };
union Storage { void* align; unsigned char bytes[32]; };

typedef void* (*GetFn)(void*);
typedef int (*ResolveFn)(void*, const void*, void**, unsigned);
typedef void (*StringCtor)(void*, const char*);
typedef void (*StringDtor)(void*);
typedef bool (*StringLess)(const void*, const void*, const void*);
typedef void (*MutexFn)(void*);
typedef void* (*TreeNext)(void*);
typedef void (*EntryCtor)(void*, int, int, const uint32_t*);
// QNX C++ resource-handle returns use an explicit hidden result pointer.
typedef void (*RegisterFile)(uint32_t*, void*, unsigned, const void*);
typedef void (*LookupEntry)(void**, void*, unsigned);
typedef int (*AddEntry)(void*, void**);
typedef void (*SetHandle)(void*, const uint32_t*);
typedef void (*SetState)(void*, int);
typedef int (*SetTimer)(void*, void*, void*, int, unsigned, unsigned, unsigned);

pthread_mutex_t s_mutex = PTHREAD_MUTEX_INITIALIZER;
LogFn s_log = NULL;
bool s_connected = false, s_selected = false, s_stopping = false;
bool s_scheduled = false, s_rejected = false;
bool s_nativeRejected = false; // HMI thread only; never read by PluginApp dispatcher
void* s_unit = NULL;
void* s_entry = NULL;
void** s_originalVtable = NULL;
void* s_vtable[2 + kEntrySlots];
int s_shown = -1, s_timerTarget = 0;
unsigned s_attempts = 0;
unsigned s_dispatcherAttempts = 0;
uint32_t s_text = 0, s_icon = 0;
void** s_managerGlobal = NULL;
GetFn s_getResolver = NULL;
ResolveFn s_resolve = NULL;
StringCtor s_capuCtor = NULL;
StringDtor s_capuDtor = NULL;
void* s_dispatcher = NULL;
void* s_registry = NULL;
void* s_resourceManager = NULL;
void* s_padManager = NULL;
unsigned s_padProbeAttempts = 0;
bool s_padProbeDone = false;
char s_probeMarker[64] = "";
void* s_variantServer = NULL;
void* s_carplayService = NULL;
void* s_uiFactory = NULL;
void* s_sceneManager = NULL;
StringCtor s_u16Ctor = NULL, s_charCtor = NULL;
StringDtor s_u16Dtor = NULL, s_charDtor = NULL;
StringLess s_less = NULL;
MutexFn s_take = NULL, s_give = NULL;
TreeNext s_next = NULL;
RegisterFile s_registerFile = NULL;

void log(const char* message) { if (s_log) s_log(message); }
void* word(const void* p, size_t offset) {
    return *reinterpret_cast<void* const*>(static_cast<const char*>(p) + offset);
}
void** vtable(void* p) { return *reinterpret_cast<void***>(p); }
const char* typeName(void* p) {
    if (!p || !vtable(p) || !vtable(p)[-1]) return "";
    const char* name = static_cast<const char*>(word(vtable(p)[-1], sizeof(void*)));
    return name ? name : "";
}
bool resolveService(void* scope, const char* name, void*& result) {
    if (result) return true;
    Storage key;
    memset(&key, 0, sizeof(key));
    s_capuCtor(&key, name);
    void* out = NULL;
    const int rc = s_resolve(scope, &key, &out, 0);
    s_capuDtor(&key);
    char message[192];
    if (rc == 0 && out) {
        // The process-global scope retains the proxy. Keep its service for
        // the same HMI lifetime as the menu entry and the pinned library.
        result = out;
        snprintf(message, sizeof(message), "[Home] resolve(%s) -> rc %d, %p", name, rc, out);
        log(message);
        return true;
    }
    if (s_dispatcherAttempts == 0 || s_dispatcherAttempts == 29) {
        snprintf(message, sizeof(message), "[Home] resolve(%s) -> rc %d, %p; waiting", name, rc, out);
        log(message);
    }
    return false;
}
bool resolveServices() {
    void* manager = *s_managerGlobal;
    if (!manager) {
        if (!s_dispatcherAttempts) log("[Home] global plugin manager unavailable; waiting");
        return false;
    }
    if (strcmp(typeName(manager), "N9hmiplugin17CHmiPluginManagerE")) {
        log("[Home] unexpected global plugin manager type; shortcut disabled");
        s_rejected = true;
        return false;
    }
    // getResolver() returns const boost::shared_ptr<PluginProxyScope>&,
    // NOT IDependencyResolver*. Its first word is the complete scope pointer.
    void* shared = s_getResolver(manager);
    void* scope = shared ? word(shared, 0) : NULL;
    if (!scope) {
        if (!s_dispatcherAttempts) log("[Home] global dependency scope unavailable; waiting");
        return false;
    }
    if (strcmp(typeName(scope), "N15PluginFramework16PluginProxyScopeE")) {
        log("[Home] unexpected dependency scope type; shortcut disabled");
        s_rejected = true;
        return false;
    }
    // Use the exported method on the complete scope. The resolver interface
    // is a secondary base at +4; calling its slots on the complete object
    // would select the wrong functions. Do not use the thread-local cache.
    const bool dispatcher = resolveService(scope, "CHmiMainDispatcher", s_dispatcher);
    const bool registry = resolveService(scope, "CHmiMenuProviderRegistry", s_registry);
    const bool resources = resolveService(scope, "IHmiResourceManager", s_resourceManager);
    // Optional read-only inspection of the separate native pad registry.
    // Its absence must not disable the older main-menu experiment.
    resolveService(scope, "IHmiPadManager", s_padManager);
    // Resolve before publishing the HMI timer; it may later be put in probe
    // mode without racing updates of these pointers from another thread.
    resolveService(scope, "IHmiVariantServer", s_variantServer);
    resolveService(scope, "IHmiCarPlayService", s_carplayService);
    resolveService(scope, "IHmiUIFactory", s_uiFactory);
    // CHmiSceneManager is obtained by home_selection through the native
    // thread-local getter on AppProcUnit; the global scope cannot resolve it.
    return dispatcher && registry && resources;
}

void probeNativeState() {
    char message[256];
    if (s_carplayService && reinterpret_cast<uintptr_t>(vtable(s_carplayService)) == 0x02c52bd0u &&
        !strcmp(typeName(s_carplayService), "18CHmiCarPlayService")) {
        // Same byte returned by the native availability getter at 0x45e1b8.
        const unsigned available = *reinterpret_cast<unsigned char*>(static_cast<char*>(s_carplayService) + 0x60);
        snprintf(message, sizeof(message), "[Home] native snapshot: CarPlay available %u", available);
        log(message);
    } else log("[Home] native snapshot: CarPlay service type/interface not verified; availability not read");
    struct stat st;
    const uintptr_t expected = reinterpret_cast<uintptr_t>(dlsym(RTLD_DEFAULT, "_ZTV17CHmiVariantServer"));
    typedef bool (*VariantFn)(void*, unsigned);
    VariantFn query = reinterpret_cast<VariantFn>(dlsym(RTLD_DEFAULT, "_ZN17CHmiVariantServer12isVariantSetEj"));
    if (s_variantServer && query && expected &&
        stat("/opt/hmi/ID5/lib/libhmicoding.so", &st) == 0 && st.st_size == 923344 &&
        reinterpret_cast<uintptr_t>(vtable(s_variantServer)) == expected + 8 &&
        !strcmp(typeName(s_variantServer), "17CHmiVariantServer")) {
        const unsigned ids[] = { 0x5152, 0x5153, 0x5381, 0x5382, 0x5383, 0x9c41, 0x9c66 };
        for (unsigned n = 0; n < sizeof(ids) / sizeof(ids[0]); ++n) {
            snprintf(message, sizeof(message), "[Home] native snapshot: variant 0x%x = %u", ids[n], query(s_variantServer, ids[n]) ? 1u : 0u);
            log(message);
        }
    } else log("[Home] native snapshot: variant server not verified; coding not read");
}

void refreshProbeMarker() {
    char marker[64] = "";
    FILE* file = fopen(kProbe, "r");
    if (file) {
        if (!fgets(marker, sizeof(marker), file)) strcpy(marker, "snapshot");
        fclose(file);
        for (char* p = marker; *p; ++p) if (*p == '\r' || *p == '\n') { *p = 0; break; }
        if (!marker[0]) strcpy(marker, "snapshot");
    }
    if (strcmp(marker, s_probeMarker)) {
        strcpy(s_probeMarker, marker);
        s_padProbeDone = false;
        s_padProbeAttempts = 0;
        char message[128];
        snprintf(message, sizeof(message), "[Home] native snapshot marker: %s", marker[0] ? marker : "probe disabled");
        log(message);
    }
}

void probeDashboardPads() {
    if (s_padProbeDone || s_padProbeAttempts >= 30) return;
    ++s_padProbeAttempts;
    if (!s_padManager) {
        log("[Home] pad probe: IHmiPadManager was not resolved; no dashboard objects inspected");
        s_padProbeDone = true;
        return;
    }
    // Layout verified in CHmiPadManager::registerPad (0x0188db80) and its
    // lookup (0x0188b6e4): outer map at +8, header +0xc, root +0x10;
    // node key int at +0x10, inner map header +0x18, root +0x1c;
    // inner node key uint16 at +0x10, controller pointer at +0x14.
    // Read on the native AppProcUnit only. Do not register, select or modify
    // any native pad/controller/model while its ownership is unverified.
    const uintptr_t expected = reinterpret_cast<uintptr_t>(dlsym(RTLD_DEFAULT, "_ZTV14CHmiPadManager"));
    if (!expected || reinterpret_cast<uintptr_t>(vtable(s_padManager)) != expected + 8 ||
        strcmp(typeName(s_padManager), "14CHmiPadManager")) {
        log("[Home] pad probe: unexpected manager interface/vtable; inspection skipped");
        s_padProbeDone = true;
        return;
    }
    if (s_padProbeAttempts != 1 && s_padProbeAttempts != 30) return;
    if (s_probeMarker[0]) probeNativeState();
    char message[256];
    void* outerHeader = static_cast<char*>(s_padManager) + 0xc;
    void* parent = word(s_padManager, 0x14); // leftmost outer node
    unsigned parents = 0, pads = 0;
    bool carplayFound = false;
    for (; parent && parent != outerHeader && parents++ < 64; parent = s_next(parent)) {
        const int state = *reinterpret_cast<int*>(static_cast<char*>(parent) + 0x10);
        void* innerHeader = static_cast<char*>(parent) + 0x18;
        void* pad = word(parent, 0x20); // leftmost inner node
        unsigned count = 0;
        for (; pad && pad != innerHeader && count++ < 64; pad = s_next(pad)) {
            const unsigned id = *reinterpret_cast<unsigned short*>(static_cast<char*>(pad) + 0x10);
            void* controller = word(pad, 0x14);
            ++pads;
            snprintf(message, sizeof(message), "[Home] pad probe: parent state 0x%x, pad 0x%x, controller %p (%s)",
                state, id, controller, typeName(controller));
            log(message);
            if (id == 0x2739 && controller && !strcmp(typeName(controller), "24CHmiCarPlayPadController"))
                carplayFound = true;
        }
    }
    snprintf(message, sizeof(message), "[Home] pad probe: %u pads inspected, native CarPlay controller %s",
        pads, carplayFound ? "present" : "not found");
    log(message);
    s_padProbeDone = carplayFound || s_padProbeAttempts == 30;
}

// First verify the on-disk executable before dereferencing any fixed address.
// Check matching exported anchor as well as constructor and primary vtable.
bool profileMatches() {
    struct stat st;
    if (stat(kExecutable, &st) != 0 || st.st_size != 59792948) return false;
    if (stat("/opt/hmi/ID5/lib/libhmicom.so", &st) != 0 || st.st_size != 158868) return false;
    if (stat("/opt/hmi/ID5/lib/libhmidb.so", &st) != 0 || st.st_size != 1378852) return false;
    if (stat("/opt/hmi/ID5/lib/libhmiplugin.so", &st) != 0 || st.st_size != 199520) return false;
    if (reinterpret_cast<uintptr_t>(dlsym(RTLD_DEFAULT, "_ZTV23CHmiApplicationAbstract")) != kApplicationVtableSymbol)
        return false;
    const uint32_t expectedCtor[] = { 0xe92d4870u, 0xe28db010u, 0xe24dd014u, 0xe1a05002u };
    const uint32_t expectedVtable[] = { 0x00336238u, 0x003361d8u, 0x00335f5cu, 0x00335f08u };
    FILE* f = fopen(kExecutable, "rb");
    if (!f) return false;
    uint32_t data[4];
    bool ok = fseek(f, (long)(kCtor - 0x100000u), SEEK_SET) == 0 &&
        fread(data, sizeof(data), 1, f) == 1 && !memcmp(data, expectedCtor, sizeof(data));
    if (ok) ok = fseek(f, (long)(kEntryVtable - 0x100000u), SEEK_SET) == 0 &&
        fread(data, sizeof(data), 1, f) == 1 && !memcmp(data, expectedVtable, sizeof(data));
    fclose(f);
    if (!ok) return false;
    return !memcmp(reinterpret_cast<const void*>(kCtor), expectedCtor, sizeof(expectedCtor)) &&
        !memcmp(reinterpret_cast<const void*>(kEntryVtable), expectedVtable, sizeof(expectedVtable));
}

bool symbols() {
    s_managerGlobal = reinterpret_cast<void**>(dlsym(RTLD_DEFAULT,
        "_ZN9hmiplugin17CHmiPluginManager19s_pHmiPluginManagerE"));
    s_getResolver = reinterpret_cast<GetFn>(dlsym(RTLD_DEFAULT,
        "_ZN9hmiplugin17CHmiPluginManager11getResolverEv"));
    s_resolve = reinterpret_cast<ResolveFn>(dlsym(RTLD_DEFAULT,
        "_ZN15PluginFramework16PluginProxyScope33requestPluginInstanceSyncInternalERKN4capu6StringEPPvj"));
    s_capuCtor = reinterpret_cast<StringCtor>(dlsym(RTLD_DEFAULT, "_ZN4capu6StringC1EPKc"));
    s_capuDtor = reinterpret_cast<StringDtor>(dlsym(RTLD_DEFAULT, "_ZN4capu6StringD1Ev"));
    s_u16Ctor = reinterpret_cast<StringCtor>(dlsym(RTLD_DEFAULT, "_ZN10THmiStringItEC1ItvEEPKc"));
    s_u16Dtor = reinterpret_cast<StringDtor>(dlsym(RTLD_DEFAULT, "_ZN10THmiStringItED1Ev"));
    s_charCtor = reinterpret_cast<StringCtor>(dlsym(RTLD_DEFAULT, "_ZN10THmiStringIcEC1EPKc"));
    s_charDtor = reinterpret_cast<StringDtor>(dlsym(RTLD_DEFAULT, "_ZN10THmiStringIcED1Ev"));
    s_less = reinterpret_cast<StringLess>(dlsym(RTLD_DEFAULT, "_ZNKSt4lessI10THmiStringItEEclERKS1_S4_"));
    s_take = reinterpret_cast<MutexFn>(dlsym(RTLD_DEFAULT, "_ZN8COSMutex4takeEv"));
    s_give = reinterpret_cast<MutexFn>(dlsym(RTLD_DEFAULT, "_ZN8COSMutex4giveEv"));
    s_next = reinterpret_cast<TreeNext>(dlsym(RTLD_DEFAULT, "_ZSt18_Rb_tree_incrementPSt18_Rb_tree_node_base"));
    s_registerFile = reinterpret_cast<RegisterFile>(dlsym(RTLD_DEFAULT,
        "_ZN19CHmiResourceManager27registerDynamicFileResourceEN18SHmiResourceHandle5ETypeERK10THmiStringIcE"));
    return s_managerGlobal && s_getResolver && s_resolve && s_capuCtor && s_capuDtor &&
        s_u16Ctor && s_u16Dtor && s_charCtor && s_charDtor && s_less && s_take && s_give && s_next && s_registerFile;
}

void* appUnit(void* dispatcher) {
    if (!dispatcher) return NULL;
    void* result = NULL;
    char* d = static_cast<char*>(dispatcher);
    s_take(d + 0x18);
    void* header = d + 4;
    unsigned count = 0;
    for (void* node = word(d, 0xc); node && node != header && !result && count++ < 256; node = s_next(node)) {
        void** it = static_cast<void**>(word(node, 0x14));
        void** end = static_cast<void**>(word(node, 0x18));
        for (unsigned n = 0; it && it != end && n++ < 256; ++it)
            if (*it && !strcmp(typeName(*it), "15CHmiAppProcUnit")) { result = *it; break; }
    }
    s_give(d + 0x18);
    return result;
}

void* mainProvider() {
    void* registry = s_registry;
    if (!registry) return NULL;
    Storage name;
    memset(&name, 0, sizeof(name));
    s_u16Ctor(&name, "ST_Start_Main_Selection");
    char* r = static_cast<char*>(registry);
    void* header = r + 8;
    void* best = header;
    unsigned count = 0;
    for (void* node = word(r, 0xc); node && count++ < 256; ) {
        if (!s_less(r + 4, static_cast<char*>(node) + 0x10, &name)) { best = node; node = word(node, 8); }
        else node = word(node, 0xc);
    }
    void* result = best != header && !s_less(r + 4, &name, static_cast<char*>(best) + 0x10) ? word(best, 0x14) : NULL;
    s_u16Dtor(&name);
    return result;
}

void releaseLookup(void* entry) {
    // Lookup returns an intrusive reference. The provider (and our own entry's
    // extra reference) retain the object; no deleting destructor is needed here.
    if (entry) --*reinterpret_cast<unsigned*>(static_cast<char*>(entry) + 4);
}
void* byFocus(void* provider, unsigned focus = kFocus) {
    void* entry = NULL;
    reinterpret_cast<LookupEntry>(vtable(provider)[6])(&entry, provider, focus);
    return entry;
}

uint32_t entryWord(void* entry, unsigned offset) {
    return *reinterpret_cast<uint32_t*>(static_cast<char*>(entry) + offset);
}
void logEntry(const char* name, void* entry) {
    char message[256];
    snprintf(message, sizeof(message),
        "[Home] %s: focus 0x%x, state %d, availability %u, order 0x%08x, label 0x%08x, icon 0x%08x",
        name, entryWord(entry, 0x78), (int)entryWord(entry, 0x68), entryWord(entry, 0x24),
        entryWord(entry, 0x74), entryWord(entry, 0x38), entryWord(entry, 0x30));
    log(message);
}

uint32_t shortcutOrder(void* provider) {
    // Native registration assigns entry slot 34 before addEntry. The base
    // constructor leaves the -0x30000 default instead of a configured position.
    // Follow the live CarPlay order, without changing the CarPlay entry.
    uint32_t order = 0x00080000u;
    void* carplay = byFocus(provider, 0x2535);
    if (carplay) {
        logEntry("native CarPlay entry", carplay);
        const uint32_t nativeOrder = entryWord(carplay, 0x74);
        if (nativeOrder > 0 && nativeOrder < 0x7fff0000u && (nativeOrder & 0xffffu) != 0xffffu)
            order = nativeOrder + 1;
        releaseLookup(carplay);
    } else log("[Home] no native CarPlay entry; using standalone order 0x00080000");
    return order;
}

bool resources() {
    if ((s_text >> 24) == 0x24 && (s_icon >> 24) == 0x10) return true;
    void* manager = s_resourceManager;
    if (!manager) return false;
    // Resolve the complete CHmiResourceManager from its interface subobject.
    ptrdiff_t top = reinterpret_cast<ptrdiff_t*>(vtable(manager))[-2];
    void* complete = static_cast<char*>(manager) + top;
    if (strcmp(typeName(complete), "19CHmiResourceManager")) return false;
    Storage path;
    memset(&path, 0, sizeof(path));
    if (!s_text) {
        s_charCtor(&path, kText);
        s_registerFile(&s_text, complete, 0x24, &path); // ASCII text file
        s_charDtor(&path);
    }
    if (!s_icon) {
        s_charCtor(&path, kIcon);
        s_registerFile(&s_icon, complete, 0x10, &path); // PNG file
        s_charDtor(&path);
    }
    return (s_text >> 24) == 0x24 && (s_icon >> 24) == 0x10;
}

int selected(void*, int) {
    pthread_mutex_lock(&s_mutex);
    if (!s_stopping && s_connected && nbt::flagSet(kEnable)) s_selected = true;
    pthread_mutex_unlock(&s_mutex);
    return 0;
}

bool createEntry() {
    void* provider = mainProvider();
    if (!provider) return false;
    void* existing = byFocus(provider);
    if (existing) {
        releaseLookup(existing);
        log("[Home] focus 0x7ab1 is occupied; shortcut disabled");
        s_nativeRejected = true;
        return false;
    }
    if (!resources()) return false;
    const uint32_t order = shortcutOrder(provider);
    void* entry = ::operator new(kEntryBytes);
    memset(entry, 0, kEntryBytes);
    // This entry has a custom execute callback, not a native HMI state.
    // -1 is the base entry's unset-state sentinel; do not associate it with
    // state 1, whose availability the native setter could otherwise change.
    reinterpret_cast<EntryCtor>(kCtor)(entry, kFocus, -1, &s_text);
    if (reinterpret_cast<uintptr_t>(vtable(entry)) != kEntryVtable || strcmp(typeName(entry), "17CHmiMainMenuEntry")) {
        log("[Home] unexpected constructed entry; shortcut disabled");
        s_nativeRejected = true;
        return false; // leave allocated native object intact rather than guessing its destructor
    }
    s_originalVtable = vtable(entry);
    memcpy(s_vtable, s_originalVtable - 2, sizeof(s_vtable));
    s_vtable[2 + 2] = reinterpret_cast<void*>(&selected);
    *reinterpret_cast<void***>(entry) = s_vtable + 2;
    reinterpret_cast<SetHandle>(vtable(entry)[19])(entry, &s_text);
    reinterpret_cast<SetHandle>(vtable(entry)[18])(entry, &s_icon);
    reinterpret_cast<SetState>(vtable(entry)[34])(entry, (int)order);
    logEntry("Android Auto entry before add", entry);
    *reinterpret_cast<unsigned*>(static_cast<char*>(entry) + 4) += 2;
    void* tmp = entry;
    reinterpret_cast<AddEntry>(vtable(provider)[2])(provider, &tmp);
    releaseLookup(entry); // release temporary, retain one for HMI lifetime
    existing = byFocus(provider);
    const bool found = existing == entry;
    releaseLookup(existing);
    if (!found) {
        *reinterpret_cast<void***>(entry) = s_originalVtable;
        log("[Home] provider did not retain the shortcut; disabled");
        s_nativeRejected = true;
        return false;
    }
    s_entry = entry;
    s_shown = -1;
    log("[Home] experimental native main-menu entry registered (focus 0x7ab1)");
    return true;
}

void onTimer(void*, unsigned, unsigned, unsigned);
void nativeShortcutSelected() { selected(NULL, 0); }
int arm() {
    void* timer = reinterpret_cast<GetFn>(vtable(s_unit)[3])(s_unit);
    if (!timer) return 0;
    return reinterpret_cast<SetTimer>(vtable(timer)[1])(timer, &s_timerTarget,
        reinterpret_cast<void*>(&onTimer), 0, 1000, 0, 0);
}
void onTimer(void*, unsigned, unsigned, unsigned) {
    pthread_mutex_lock(&s_mutex);
    const bool stopping = s_stopping;
    const bool probeOnly = access(kProbe, F_OK) == 0;
    const bool want = !stopping && !probeOnly && s_connected && nbt::flagSet(kEnable);
    pthread_mutex_unlock(&s_mutex);
    const bool nativeVisibility = updateNativeVisibility(s_uiFactory, s_variantServer,
        s_carplayService, want, probeOnly, stopping, s_log);
    updateNativeSelection(s_sceneManager, s_carplayService, nativeVisibility && want,
        probeOnly, stopping, s_log, &nativeShortcutSelected);
    if (!stopping) {
        refreshProbeMarker();
        if (want || probeOnly) probeDashboardPads();
    }
    if (!nativeVisibility && want && !s_entry && !s_nativeRejected && !createEntry()) {
        if (++s_attempts == 1) log("[Home] waiting for main-menu provider and resource manager");
        if (s_attempts >= 30 && !s_nativeRejected) {
            s_nativeRejected = true;
            log("[Home] provider/resources unavailable after 30 attempts; shortcut disabled");
        }
    }
    if (s_entry && s_shown != (int)want) {
        // Same state transition used by onCarPlayStateChanged: 2 available, 0 hidden.
        reinterpret_cast<SetState>(vtable(s_entry)[13])(s_entry, want ? 2 : 0);
        s_shown = want;
        log(want ? "[Home] shortcut available" : "[Home] shortcut unavailable");
        logEntry("Android Auto entry after availability update", s_entry);
    }
    if (stopping || s_nativeRejected) {
        if (s_entry) *reinterpret_cast<void***>(s_entry) = s_originalVtable;
        return;
    }
    if (!arm()) log("[Home] timer re-arm failed");
}
} // namespace

void start(LogFn logger) {
    if (!s_log) s_log = logger;
    pthread_mutex_lock(&s_mutex);
    s_stopping = false;
    pthread_mutex_unlock(&s_mutex);
}
bool poll(bool connected) {
    pthread_mutex_lock(&s_mutex);
    s_connected = connected;
    const bool probeOnly = access(kProbe, F_OK) == 0;
    const bool open = s_selected && connected && !s_stopping && !probeOnly && nbt::flagSet(kEnable);
    s_selected = false;
    pthread_mutex_unlock(&s_mutex);
    if (!s_scheduled && !s_rejected && (probeOnly || (connected && nbt::flagSet(kEnable)))) {
        if (!s_dispatcherAttempts) log(probeOnly ? "[Home] read-only native comparison requested; AA connection not required" :
            "[Home] enable flag detected while connected; checking native shortcut prerequisites");
        if (!profileMatches() || !symbols()) {
            log("[Home] firmware profile or required symbols do not match; shortcut disabled");
            s_rejected = true;
            return open;
        }
        if (access(kText, R_OK) != 0 || access(kIcon, R_OK) != 0) {
            log("[Home] home-label.txt or home-icon.png missing; shortcut disabled");
            s_rejected = true;
            return open;
        }
        const bool servicesReady = resolveServices();
        if (s_rejected) return open;
        s_unit = servicesReady ? appUnit(s_dispatcher) : NULL;
        if (!s_unit) {
            if (s_dispatcherAttempts == 0 || s_dispatcherAttempts == 29)
                log(servicesReady ? "[Home] services resolved, but CHmiAppProcUnit not found; waiting" :
                    "[Home] native dependency services unavailable; waiting");
            if (++s_dispatcherAttempts >= 30) {
                log("[Home] native dispatch unit unavailable after 30 polls; shortcut disabled until HMI restart");
                s_rejected = true;
            }
            return open;
        }
        log("[Home] native dispatch unit found; scheduling shortcut registration");
        // Native providers retain the entry for HMI lifetime. Pin this library
        // so a queued timer/entry callback cannot point into unloaded code.
        void* pin = dlopen("/opt/hmi/ID5/data/ro/Plugins/NbtAad/libNbtAad.so", RTLD_NOW);
        if (!pin) { log("[Home] cannot pin plugin library; shortcut disabled"); s_rejected = true; return open; }
        if (dlsym(pin, "nbtAadHomePinAnchor") != reinterpret_cast<void*>(&nbtAadHomePinAnchor)) {
            dlclose(pin);
            s_rejected = true;
            log("[Home] installed plugin differs from the loaded module; reboot before enabling the shortcut");
            return open;
        }
        if (arm()) { s_scheduled = true; log("[Home] native HMI-thread polling started"); }
        else { dlclose(pin); s_rejected = true; log("[Home] cannot arm HMI timer; shortcut disabled"); }
    }
    return open;
}
void stop() {
    pthread_mutex_lock(&s_mutex);
    s_stopping = true;
    s_connected = s_selected = false;
    pthread_mutex_unlock(&s_mutex);
}
#else
void start(LogFn) {}
bool poll(bool) { return false; }
void stop() {}
#endif
} }
