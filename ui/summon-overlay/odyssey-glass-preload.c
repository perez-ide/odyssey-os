/*
 * Lightweight LD_PRELOAD Wayland helper for Odyssey Summon on Cutefish 1.0.
 * Enables Cutefish compositor GPU Liquid Glass refraction/blur and disables
 * the rectangular server-side shadow/frame around the frameless capsule.
 */

#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

struct wl_display;
struct wl_proxy;
struct wl_object;

struct wl_array {
    size_t size;
    size_t alloc;
    void *data;
};

struct wl_message {
    const char *name;
    const char *signature;
    const struct wl_interface **types;
};

struct wl_interface {
    const char *name;
    int version;
    int method_count;
    const struct wl_message *methods;
    int event_count;
    const struct wl_message *events;
};

/* wl_object starts with const struct wl_interface *interface at offset 0 */
struct wl_proxy_head {
    const struct wl_interface *interface;
};

union wl_argument {
    int32_t i;
    uint32_t u;
    int32_t f;
    const char *s;
    struct wl_object *o;
    uint32_t n;
    struct wl_array *a;
    int32_t h;
};

struct wl_registry_listener {
    void (*global)(void *data, struct wl_proxy *wl_registry, uint32_t name,
                   const char *interface, uint32_t version);
    void (*global_remove)(void *data, struct wl_proxy *wl_registry, uint32_t name);
};

typedef struct wl_display *(*fn_wl_display_connect)(const char *);
typedef struct wl_display *(*fn_wl_display_connect_to_fd)(int);
typedef int (*fn_wl_display_roundtrip)(struct wl_display *);
typedef const char *(*fn_wl_proxy_get_class)(struct wl_proxy *);
typedef int (*fn_wl_proxy_add_listener)(struct wl_proxy *, void (**)(void), void *);
typedef struct wl_proxy *(*fn_wl_proxy_marshal_array_flags)(
    struct wl_proxy *, uint32_t, const struct wl_interface *, uint32_t, uint32_t, union wl_argument *);

static fn_wl_display_connect real_connect = NULL;
static fn_wl_display_connect_to_fd real_connect_fd = NULL;
static fn_wl_display_roundtrip real_roundtrip = NULL;
static fn_wl_proxy_get_class real_get_class = NULL;
static fn_wl_proxy_add_listener real_add_listener = NULL;
static fn_wl_proxy_marshal_array_flags real_marshal_array = NULL;
static const struct wl_interface *real_wl_registry_iface = NULL;
static const struct wl_interface *real_wl_surface_iface = NULL;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static __thread int g_in_hook = 0;

static struct wl_display *g_display = NULL;
static struct wl_proxy *g_target_surface = NULL;
static struct wl_proxy *g_blur_mgr = NULL;
static struct wl_proxy *g_hints_mgr = NULL;
static int g_applied = 0;

static const struct wl_interface *blur_types_o[2] = {NULL, NULL};
static const struct wl_interface *blur_types_oiiiii[6] = {NULL, NULL, NULL, NULL, NULL, NULL};

static const struct wl_message cutefish_blur_requests[] = {
    {"destroy", "", NULL},
    {"set", "oiiiii", blur_types_oiiiii},
    {"unset", "o", blur_types_o},
    {"set_glass", "o", blur_types_o},
    {"unset_glass", "o", blur_types_o},
    {"set_glass_material", "offfffff", blur_types_oiiiii},
    {"set_glass_lighting", "offffff", blur_types_oiiiii},
    {"set_glass_tint", "offff", blur_types_oiiiii},
    {"set_shape", "oa", blur_types_o},
    {"unset_shape", "o", blur_types_o},
    {"set_glass_saturation", "of", blur_types_o},
    {"set_glass_rim", "of", blur_types_o},
    {"set_over_subsurfaces", "oiiiii", blur_types_oiiiii},
    {"unset_over_subsurfaces", "o", blur_types_o},
    {"set_over_subsurfaces_shape", "oa", blur_types_o},
    {"unset_over_subsurfaces_shape", "o", blur_types_o},
    {"set_over_subsurfaces_fill", "offffuffff", blur_types_oiiiii},
};

static const struct wl_interface cutefish_surface_blur_iface = {
    "cutefish_surface_blur_v1",
    1,
    17,
    cutefish_blur_requests,
    0,
    NULL,
};

static const struct wl_interface *hints_types_ou[2] = {NULL, NULL};
static const struct wl_interface *hints_types_8[8] = {NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL};

static const struct wl_message cutefish_hints_requests[] = {
    {"destroy", "", NULL},
    {"set_skip_taskbar", "ou", hints_types_ou},
    {"set_always_on_top", "ou", hints_types_ou},
    {"set_resize_anchor", "ou", hints_types_ou},
    {"set_server_resize", "ou", hints_types_ou},
    {"set_restore_id", "os", hints_types_ou},
    {"set_restore_size", "oii", hints_types_8},
    {"set_placement_anchor", "oiiiiuu", hints_types_8},
    {"unset_placement_anchor", "o", hints_types_ou},
    {"set_body_shape", "oa", hints_types_ou},
    {"unset_body_shape", "o", hints_types_ou},
    {"set_shadow", "ou", hints_types_ou},
    {"set_opacity", "of", hints_types_ou},
    {"hide_application", "o", hints_types_ou},
    {"set_fullscreen_bars", "oiu", hints_types_8},
    {"set_level", "ou", hints_types_ou},
};

static const struct wl_message cutefish_hints_events[] = {
    {"interactive_resize", "ou", hints_types_ou},
    {"work_area", "siiiiu", hints_types_8},
    {"fullscreen_reveal", "oiu", hints_types_8},
};

static const struct wl_interface cutefish_window_hints_iface = {
    "cutefish_window_hints_v1",
    1,
    16,
    cutefish_hints_requests,
    3,
    cutefish_hints_events,
};

static void *g_wl_handle = NULL;

static void *resolve_wl_sym(const char *name) {
    void *sym = dlsym(RTLD_NEXT, name);
    if (sym) {
        return sym;
    }
    if (!g_wl_handle) {
        g_wl_handle = dlopen("libwayland-client.so.0", RTLD_LAZY | RTLD_NOLOAD);
        if (!g_wl_handle) {
            g_wl_handle = dlopen("libwayland-client.so.0", RTLD_LAZY);
        }
    }
    return g_wl_handle ? dlsym(g_wl_handle, name) : NULL;
}

static void init_syms(void) {
    if (!real_marshal_array) {
        real_marshal_array = (fn_wl_proxy_marshal_array_flags)resolve_wl_sym("wl_proxy_marshal_array_flags");
        real_get_class = (fn_wl_proxy_get_class)resolve_wl_sym("wl_proxy_get_class");
        real_add_listener = (fn_wl_proxy_add_listener)resolve_wl_sym("wl_proxy_add_listener");
        real_roundtrip = (fn_wl_display_roundtrip)resolve_wl_sym("wl_display_roundtrip");
        real_wl_registry_iface = (const struct wl_interface *)resolve_wl_sym("wl_registry_interface");
        real_wl_surface_iface = (const struct wl_interface *)resolve_wl_sym("wl_surface_interface");
        if (real_wl_surface_iface) {
            blur_types_o[0] = real_wl_surface_iface;
            blur_types_oiiiii[0] = real_wl_surface_iface;
            hints_types_ou[0] = real_wl_surface_iface;
            hints_types_8[0] = real_wl_surface_iface;
        }
    }
}

static void on_global(void *data, struct wl_proxy *registry, uint32_t name,
                      const char *interface, uint32_t version) {
    (void)data;
    (void)version;
    if (strcmp(interface, "cutefish_surface_blur_v1") == 0 && !g_blur_mgr && real_marshal_array) {
        union wl_argument args[4];
        args[0].u = name;
        args[1].s = cutefish_surface_blur_iface.name;
        args[2].u = 1;
        args[3].o = NULL;
        g_blur_mgr = real_marshal_array(registry, 0, &cutefish_surface_blur_iface, 1, 0, args);
    } else if (strcmp(interface, "cutefish_window_hints_v1") == 0 && !g_hints_mgr && real_marshal_array) {
        union wl_argument args[4];
        args[0].u = name;
        args[1].s = cutefish_window_hints_iface.name;
        args[2].u = 1;
        args[3].o = NULL;
        g_hints_mgr = real_marshal_array(registry, 0, &cutefish_window_hints_iface, 1, 0, args);
    }
}

static void on_global_remove(void *data, struct wl_proxy *registry, uint32_t name) {
    (void)data;
    (void)registry;
    (void)name;
}

static const struct wl_registry_listener reg_listener = {
    .global = on_global,
    .global_remove = on_global_remove,
};

static void apply_cutefish_glass(struct wl_proxy *surface) {
    if (!g_display || !surface || !real_marshal_array || !real_wl_registry_iface || !real_add_listener || !real_roundtrip) {
        return;
    }
    if (!g_blur_mgr && !g_hints_mgr) {
        union wl_argument reg_arg[1];
        reg_arg[0].o = NULL;
        struct wl_proxy *registry = real_marshal_array(
            (struct wl_proxy *)g_display, 1, real_wl_registry_iface, 1, 0, reg_arg);
        if (registry) {
            real_add_listener(registry, (void (**)(void)) & reg_listener, NULL);
            real_roundtrip(g_display);
        }
    }

    if (g_hints_mgr) {
        union wl_argument a[2];
        a[0].o = (struct wl_object *)surface;
        a[1].u = 1;
        real_marshal_array(g_hints_mgr, 1, NULL, 1, 0, a); /* set_skip_taskbar */
        real_marshal_array(g_hints_mgr, 2, NULL, 1, 0, a); /* set_always_on_top */
        a[1].u = 0;
        real_marshal_array(g_hints_mgr, 11, NULL, 1, 0, a); /* set_shadow(0) */

        /* Non-empty unclosed body_shape suppresses Cutefish's default 1px dark window outline. */
        int32_t shape_words[12] = {
            0, 0, 0,
            1, 660 << 8, 0,
            1, 660 << 8, 94 << 8,
            1, 0, 94 << 8,
        };
        struct wl_array shape_arr = {
            .size = sizeof(shape_words),
            .alloc = sizeof(shape_words),
            .data = shape_words,
        };
        a[1].a = &shape_arr;
        real_marshal_array(g_hints_mgr, 9, NULL, 1, 0, a); /* set_body_shape */
    }

    if (g_blur_mgr) {
        union wl_argument b[6];
        b[0].o = (struct wl_object *)surface;
        b[1].i = 0;
        b[2].i = 0;
        b[3].i = 660;
        b[4].i = 54;
        b[5].i = 27;
        real_marshal_array(g_blur_mgr, 1, NULL, 1, 0, b); /* set backdrop blur for input capsule */

        union wl_argument g[1];
        g[0].o = (struct wl_object *)surface;
        real_marshal_array(g_blur_mgr, 3, NULL, 1, 0, g); /* set_glass */

        union wl_argument r[2];
        r[0].o = (struct wl_object *)surface;
        r[1].f = 256;
        real_marshal_array(g_blur_mgr, 11, NULL, 1, 0, r); /* set_glass_rim(1.0) */
    }
}

static int is_get_xdg_surface(struct wl_proxy *proxy, uint32_t opcode) {
    if (g_in_hook || !proxy || !real_get_class) {
        return 0;
    }
    const char *cls = real_get_class(proxy);
    return (cls && strcmp(cls, "xdg_wm_base") == 0 && opcode == 2);
}

static void handle_xdg_surface_hook(union wl_argument *args) {
    if (g_in_hook || !args || !args[1].o) {
        return;
    }
    pthread_mutex_lock(&g_lock);
    if (!g_applied) {
        g_target_surface = (struct wl_proxy *)args[1].o;
        g_applied = 1;
        g_in_hook = 1;
        apply_cutefish_glass(g_target_surface);
        g_in_hook = 0;
    }
    pthread_mutex_unlock(&g_lock);
}

struct wl_display *wl_display_connect(const char *name) {
    if (!real_connect) {
        real_connect = (fn_wl_display_connect)resolve_wl_sym("wl_display_connect");
    }
    struct wl_display *d = real_connect ? real_connect(name) : NULL;
    if (d) {
        pthread_mutex_lock(&g_lock);
        if (!g_display) {
            g_display = d;
        }
        pthread_mutex_unlock(&g_lock);
    }
    return d;
}

struct wl_display *wl_display_connect_to_fd(int fd) {
    if (!real_connect_fd) {
        real_connect_fd = (fn_wl_display_connect_to_fd)resolve_wl_sym("wl_display_connect_to_fd");
    }
    struct wl_display *d = real_connect_fd ? real_connect_fd(fd) : NULL;
    if (d) {
        pthread_mutex_lock(&g_lock);
        if (!g_display) {
            g_display = d;
        }
        pthread_mutex_unlock(&g_lock);
    }
    return d;
}

struct wl_proxy *wl_proxy_marshal_array_flags(struct wl_proxy *proxy, uint32_t opcode,
                                               const struct wl_interface *interface,
                                               uint32_t version, uint32_t flags,
                                               union wl_argument *args) {
    init_syms();
    if (!real_marshal_array) {
        return NULL;
    }
    int hooked = is_get_xdg_surface(proxy, opcode);
    struct wl_proxy *ret = real_marshal_array(proxy, opcode, interface, version, flags, args);
    if (hooked) {
        handle_xdg_surface_hook(args);
    }
    return ret;
}

struct wl_proxy *wl_proxy_marshal_flags(struct wl_proxy *proxy, uint32_t opcode,
                                         const struct wl_interface *interface,
                                         uint32_t version, uint32_t flags, ...) {
    init_syms();
    if (!real_marshal_array || !proxy) {
        return NULL;
    }

    int hooked = is_get_xdg_surface(proxy, opcode);
    union wl_argument args[20];
    memset(args, 0, sizeof(args));
    const struct wl_proxy_head *head = (const struct wl_proxy_head *)proxy;
    const struct wl_interface *iface = head->interface;
    const char *sig = (iface && (int)opcode < iface->method_count && iface->methods)
        ? iface->methods[opcode].signature
        : "";

    va_list ap;
    va_start(ap, flags);
    int idx = 0;
    for (const char *p = sig ? sig : ""; *p && idx < 20; p++) {
        switch (*p) {
            case 'i':
            case 'h':
                args[idx++].i = va_arg(ap, int32_t);
                break;
            case 'u':
                args[idx++].u = va_arg(ap, uint32_t);
                break;
            case 'f':
                args[idx++].f = va_arg(ap, int32_t);
                break;
            case 's':
                args[idx++].s = va_arg(ap, const char *);
                break;
            case 'o':
            case 'n':
                args[idx++].o = va_arg(ap, struct wl_object *);
                break;
            case 'a':
                args[idx++].a = va_arg(ap, struct wl_array *);
                break;
            default:
                /* skip optional version digits and nullable '?' */
                break;
        }
    }
    va_end(ap);

    struct wl_proxy *ret = real_marshal_array(proxy, opcode, interface, version, flags, args);
    if (hooked) {
        handle_xdg_surface_hook(args);
    }
    return ret;
}
