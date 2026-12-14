#include <stdbool.h>
typedef struct { long seconds, nanoseconds; } Time;
typedef struct { int left, top, right, bottom; } Rect;
typedef unsigned long Milliseconds;
extern int clock_gettime(int, Time *);
extern void *dlsym(void *, const char *);
extern long write(int, const void *, unsigned long);
extern int strcmp(const char *, const char *);

#define NEXT ((void *)-1)
#define ACTIVATE "_ZN11QMetaObject8activateEP7QObjectPKS_iPPv"
#define MODE "_ZN15EPScreenModeMap16setModeForRegionERK7QRegion12EPScreenMode"
#define BOUNDS "_ZNK7QRegion12boundingRectEv"
#define CLASS_NAME "_ZNK11QMetaObject9classNameEv"

enum { Pen = 0, Mono = 1, Content = 4, RouteChanged = 0, PaginationChanged = 12 };
enum { MinimumDistinctPageMs = 400, PageModeRequestWindowMs = 100 };
static Milliseconds last_pagination;
static Milliseconds pending_until;

static Milliseconds now_ms(void)
{
    Time now;
    if (clock_gettime(1, &now) != 0) return 0;
    return (Milliseconds)now.seconds * 1000 + now.nanoseconds / 1000000;
}

static void observe_pagination(Milliseconds now)
{
    if (!now) return;
    const Milliseconds previous = __atomic_exchange_n(&last_pagination, now, __ATOMIC_RELAXED);
    if (previous && now - previous > MinimumDistinctPageMs) {
        __atomic_store_n(&pending_until, now + PageModeRequestWindowMs, __ATOMIC_RELEASE);
    }
}

static int select_page_mode(int mode, Rect rect, Milliseconds now)
{
    // Bounds measured on this app build and this Move in portrait orientation.
    if (rect.left != 0 || rect.top != 0 || rect.right != 953 || rect.bottom != 1695) return mode;
    Milliseconds deadline = __atomic_load_n(&pending_until, __ATOMIC_ACQUIRE);
    if (!now || !deadline || now > deadline ||
        !__atomic_compare_exchange_n(&pending_until, &deadline, 0, false,
                                     __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
        return mode;
    }
    return mode == Mono ? Pen : mode;
}

void observe_signal(void *, const void *, int, void **) __asm__(ACTIVATE);
void observe_signal(void *sender, const void *meta, int index, void **arguments)
{
    typedef void (*Activate)(void *, const void *, int, void **);
    if (meta && (index == RouteChanged || index == PaginationChanged)) {
        typedef const char *(*ClassName)(const void *);
        const ClassName class_name = dlsym(NEXT, CLASS_NAME);
        const char *name = class_name ? class_name(meta) : 0;
        if (name && !strcmp(name, "AppController")) {
            if (index == RouteChanged) {
                __atomic_store_n(&last_pagination, 0, __ATOMIC_RELAXED);
                __atomic_store_n(&pending_until, 0, __ATOMIC_RELEASE);
            } else {
                observe_pagination(now_ms());
            }
        }
    }
    const Activate next = dlsym(NEXT, ACTIVATE);
    next(sender, meta, index, arguments);
}

void apply_mode(void *, const void *, int) __asm__(MODE);
void apply_mode(void *map, const void *region, int mode)
{
    typedef void (*SetMode)(void *, const void *, int);
    typedef Rect (*Bounds)(const void *);
    const SetMode next = dlsym(NEXT, MODE);
    int selected = mode;
    if ((mode == Mono || mode == Content) && __atomic_load_n(&pending_until, __ATOMIC_ACQUIRE)) {
        const Bounds bounds = dlsym(NEXT, BOUNDS);
        if (bounds) selected = select_page_mode(mode, bounds(region), now_ms());
    }
    if (selected != mode) {
        static const char message[] = "[weread-direct-turn] pagination Mono -> Pen\n";
        write(2, message, sizeof(message) - 1);
    } else if (mode == Content) {
        static const char message[] = "[weread-direct-turn] retained Content request\n";
        write(2, message, sizeof(message) - 1);
    }
    next(map, region, selected);
}
