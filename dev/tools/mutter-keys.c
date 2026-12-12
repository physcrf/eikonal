/* mutter-keys.c --- FM1.7.6：通过 Mutter RemoteDesktop 注入真实键盘事件。
 *
 * 为什么不用 xdotool：XWayland 客户端收不到 XTEST（2026-12-12 实测，同机
 * xterm 对照也不收）。Mutter 的 org.gnome.Mutter.RemoteDesktop 在 session bus
 * 上提供 NotifyKeyboardKeysym，合成事件走合成器，Wayland/XWayland 客户端都收。
 *
 * 用法：
 *   mutter-keys [--delay MS] [--verbose] SEQUENCE...
 *
 * 每个 SEQUENCE 是 [mods+]key，多个 SEQUENCE 之间用空格分隔，按顺序注入：
 *   mutter-keys ctrl+s
 *   mutter-keys --delay 60 Escape
 *   mutter-keys h e l l o Return
 *   mutter-keys ctrl+alt+x
 *
 * mods: ctrl / alt / shift / super（可叠加）。key 支持：
 *   - 单个可打印 ASCII 字符（a-z A-Z 0-9 与常见标点；大写字母自动带 Shift）
 *   - 名字：Return Escape Tab BackSpace Delete space Left Right Up Down
 *           Home End Page_Up Page_Down Control_L Alt_L Shift_L Super_L
 *           F1..F12
 *
 * 退出码：0 成功；1 参数/连接/调用失败。
 *
 * 依赖：glib/gio（pkg-config gio-2.0）。构建见 dev/tools/mutter-keys。
 */

#include <gio/gio.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MUTTER_DEST "org.gnome.Mutter.RemoteDesktop"
#define MUTTER_PATH "/org/gnome/Mutter/RemoteDesktop"
#define MUTTER_IFACE "org.gnome.Mutter.RemoteDesktop"
#define SESSION_IFACE "org.gnome.Mutter.RemoteDesktop.Session"

typedef struct {
    const char *name;
    guint keysym;
} key_name;

/* keysym 值来自 X11 keysymdef.h；字母/数字的 keysym 与 ASCII 相同。 */
static const key_name key_names[] = {
    {"Return", 0xff0d},   {"Escape", 0xff1b},   {"Tab", 0xff09},
    {"BackSpace", 0xff08}, {"Delete", 0xffff},  {"space", 0x0020},
    {"Left", 0xff51},     {"Right", 0xff53},    {"Up", 0xff52},
    {"Down", 0xff54},     {"Home", 0xff50},     {"End", 0xff57},
    {"Page_Up", 0xff55},  {"Page_Down", 0xff56},
    {"Control_L", 0xffe3}, {"Alt_L", 0xffe9},   {"Shift_L", 0xffe1},
    {"Super_L", 0xffeb},
    {"F1", 0xffbe}, {"F2", 0xffbf}, {"F3", 0xffc0}, {"F4", 0xffc1},
    {"F5", 0xffc2}, {"F6", 0xffc3}, {"F7", 0xffc4}, {"F8", 0xffc5},
    {"F9", 0xffc6}, {"F10", 0xffc7}, {"F11", 0xffc8}, {"F12", 0xffc9},
    {NULL, 0},
};

static guint
char_keysym (char c)
{
    switch (c) {
    case ' ': return 0x0020;
    case '\t': return 0xff09;
    case '\n': return 0xff0d;
    case '\b': return 0xff08;
    case '!': return 0x0021; case '"': return 0x0022;
    case '#': return 0x0023; case '$': return 0x0024;
    case '%': return 0x0025; case '&': return 0x0026;
    case '\'': return 0x0027; case '(': return 0x0028;
    case ')': return 0x0029; case '*': return 0x002a;
    case '+': return 0x002b; case ',': return 0x002c;
    case '-': return 0x002d; case '.': return 0x002e;
    case '/': return 0x002f; case ':': return 0x003a;
    case ';': return 0x003b; case '<': return 0x003c;
    case '=': return 0x003d; case '>': return 0x003e;
    case '?': return 0x003f; case '@': return 0x0040;
    case '[': return 0x005b; case '\\': return 0x005c;
    case ']': return 0x005d; case '^': return 0x005e;
    case '_': return 0x005f; case '`': return 0x0060;
    case '{': return 0x007b; case '|': return 0x007c;
    case '}': return 0x007d; case '~': return 0x007e;
    default:  return (unsigned char) c;
    }
}

static gboolean
char_needs_shift (char c)
{
    return (c >= 'A' && c <= 'Z')
        || strchr ("!\"#$%&'()*+:@<>?^_{}|~", c) != NULL;
}

static guint
lookup_key (const char *name, gboolean *needs_shift, gboolean *known)
{
    *needs_shift = FALSE;
    *known = TRUE;
    if (name[0] != '\0' && name[1] == '\0') {
        *needs_shift = char_needs_shift (name[0]);
        return char_keysym (name[0]);
    }
    for (const key_name *entry = key_names; entry->name; entry++) {
        if (g_strcmp0 (entry->name, name) == 0)
            return entry->keysym;
    }
    *known = FALSE;
    return 0;
}

static guint
parse_modifier (const char *name)
{
    if (g_ascii_strcasecmp (name, "ctrl") == 0
        || g_ascii_strcasecmp (name, "control") == 0)
        return 0xffe3; /* Control_L */
    if (g_ascii_strcasecmp (name, "alt") == 0)
        return 0xffe9; /* Alt_L */
    if (g_ascii_strcasecmp (name, "shift") == 0)
        return 0xffe1; /* Shift_L */
    if (g_ascii_strcasecmp (name, "super") == 0)
        return 0xffeb; /* Super_L */
    return 0;
}

static gboolean
call_session (GDBusConnection *connection, const char *session_path,
              const char *method, GVariant *params, GError **error)
{
    GVariant *reply = g_dbus_connection_call_sync (
        connection, MUTTER_DEST, session_path, SESSION_IFACE, method,
        params, NULL, G_DBUS_CALL_FLAGS_NONE, 5000, NULL, error);
    if (reply == NULL)
        return FALSE;
    g_variant_unref (reply);
    return TRUE;
}

static gboolean
notify_keysym (GDBusConnection *connection, const char *session_path,
               guint keysym, gboolean pressed, GError **error)
{
    /* 方法签名是 NotifyKeyboardKeysym(u keysym, b state)；state=TRUE 是按下。 */
    return call_session (connection, session_path, "NotifyKeyboardKeysym",
                         g_variant_new ("(ub)", keysym, pressed), error);
}

static int
usage (void)
{
    fprintf (stderr,
             "usage: mutter-keys [--delay MS] [--verbose] SEQUENCE...\n"
             "  SEQUENCE: [ctrl+alt+shift+super+]key\n");
    return 1;
}

int
main (int argc, char **argv)
{
    guint delay_ms = 25;
    gboolean verbose = FALSE;
    int first = 1;

    while (first < argc && argv[first][0] == '-') {
        if (g_strcmp0 (argv[first], "--delay") == 0 && first + 1 < argc) {
            delay_ms = (guint) g_ascii_strtoull (argv[first + 1], NULL, 10);
            first += 2;
        } else if (g_strcmp0 (argv[first], "--verbose") == 0) {
            verbose = TRUE;
            first += 1;
        } else {
            return usage ();
        }
    }
    if (first >= argc)
        return usage ();

    GError *error = NULL;
    GDBusConnection *connection = g_bus_get_sync (G_BUS_TYPE_SESSION, NULL, &error);
    if (connection == NULL) {
        fprintf (stderr, "mutter-keys: session bus: %s\n", error->message);
        g_clear_error (&error);
        return 1;
    }

    GVariant *reply = g_dbus_connection_call_sync (
        connection, MUTTER_DEST, MUTTER_PATH, MUTTER_IFACE, "CreateSession",
        NULL, G_VARIANT_TYPE ("(o)"), G_DBUS_CALL_FLAGS_NONE, 5000, NULL,
        &error);
    if (reply == NULL) {
        fprintf (stderr, "mutter-keys: CreateSession: %s\n", error->message);
        g_clear_error (&error);
        g_object_unref (connection);
        return 1;
    }
    const char *session_path = NULL;
    g_variant_get (reply, "(&o)", &session_path);
    if (verbose)
        fprintf (stderr, "mutter-keys: session %s\n", session_path);

    /* Start 失败不致命：部分版本 CreateSession 后就能注入。 */
    if (!call_session (connection, session_path, "Start", NULL, &error)) {
        if (verbose)
            fprintf (stderr, "mutter-keys: Start: %s\n", error->message);
        g_clear_error (&error);
    }

    int status = 0;
    for (int index = first; index < argc && status == 0; index++) {
        char **parts = g_strsplit (argv[index], "+", -1);
        guint mods[8];
        int mod_count = 0;

        for (int part = 0; parts[part] != NULL; part++) {
            gboolean is_last = parts[part + 1] == NULL;
            if (!is_last) {
                guint modifier = parse_modifier (parts[part]);
                if (modifier == 0) {
                    fprintf (stderr, "mutter-keys: %s: unknown modifier\n",
                             parts[part]);
                    status = 1;
                    break;
                }
                mods[mod_count++] = modifier;
            } else {
                gboolean needs_shift = FALSE;
                gboolean known = TRUE;
                guint keysym = lookup_key (parts[part], &needs_shift, &known);
                if (!known) {
                    fprintf (stderr, "mutter-keys: %s: unknown key\n", parts[part]);
                    status = 1;
                    break;
                }
                if (needs_shift)
                    mods[mod_count++] = 0xffe1;

                for (int m = 0; m < mod_count; m++) {
                    if (!notify_keysym (connection, session_path, mods[m], TRUE, &error)) {
                        fprintf (stderr, "mutter-keys: press modifier: %s\n",
                                 error->message);
                        g_clear_error (&error);
                        status = 1;
                        break;
                    }
                }
                if (status == 0) {
                    if (!notify_keysym (connection, session_path, keysym, TRUE, &error)
                        || !notify_keysym (connection, session_path, keysym, FALSE, &error)) {
                        fprintf (stderr, "mutter-keys: key: %s\n", error->message);
                        g_clear_error (&error);
                        status = 1;
                    }
                }
                for (int m = mod_count - 1; m >= 0 && status == 0; m--) {
                    if (!notify_keysym (connection, session_path, mods[m], FALSE, &error)) {
                        fprintf (stderr, "mutter-keys: release modifier: %s\n",
                                 error->message);
                        g_clear_error (&error);
                        status = 1;
                    }
                }
            }
        }
        g_strfreev (parts);
        if (delay_ms > 0)
            usleep (delay_ms * 1000);
    }

    g_variant_unref (reply);
    g_object_unref (connection);
    return status;
}
