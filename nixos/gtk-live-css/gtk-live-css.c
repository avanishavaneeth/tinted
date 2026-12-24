/* GIO module: makes open GTK 3/4 apps reload ~/.config/gtk-{3,4}.0/gtk.css when it
 * changes. GTK is looked up at run time, so one build serves both versions. */
#include <dlfcn.h>
#include <gio/gio.h>

static void *provider;
static void (*load_path)(void *, const char *, void *); /* GTK 3 has a 3rd (error) arg */
static char *css;
static guint pending;

static gboolean reload(gpointer unused) {
  pending = 0;
  if (g_file_test(css, G_FILE_TEST_EXISTS))
    load_path(provider, css, NULL);
  return G_SOURCE_REMOVE;
}

static void changed(GFileMonitor *m, GFile *a, GFile *b, GFileMonitorEvent e, gpointer u) {
  if (pending) g_source_remove(pending);
  pending = g_timeout_add(150, reload, NULL);
}

static gboolean attach(gpointer unused) {
  guint (*major)(void) = (guint (*)(void))dlsym(RTLD_DEFAULT, "gtk_get_major_version");
  if (!major) return G_SOURCE_REMOVE; /* not a GTK app */
  gboolean four = major() == 4;
  void *(*get_target)(void) = (void *(*)(void))dlsym(RTLD_DEFAULT,
      four ? "gdk_display_get_default" : "gdk_screen_get_default");
  void *(*new_provider)(void) = (void *(*)(void))dlsym(RTLD_DEFAULT, "gtk_css_provider_new");
  void (*add)(void *, void *, guint) = (void (*)(void *, void *, guint))dlsym(RTLD_DEFAULT,
      four ? "gtk_style_context_add_provider_for_display"
           : "gtk_style_context_add_provider_for_screen");
  load_path = (void (*)(void *, const char *, void *))dlsym(RTLD_DEFAULT,
      "gtk_css_provider_load_from_path");
  if (!get_target || !new_provider || !add || !load_path) return G_SOURCE_REMOVE;
  void *target = get_target();
  if (!target) return G_SOURCE_REMOVE;

  css = g_build_filename(g_get_user_config_dir(), four ? "gtk-4.0" : "gtk-3.0", "gtk.css", NULL);
  provider = new_provider();
  add(target, provider, 801); /* just above the user stylesheet (800) */
  reload(NULL);

  GFile *file = g_file_new_for_path(css);
  GFileMonitor *mon = g_file_monitor_file(file, G_FILE_MONITOR_WATCH_MOVES, NULL, NULL);
  g_object_unref(file);
  if (mon) g_signal_connect(mon, "changed", G_CALLBACK(changed), NULL); /* kept for app lifetime */
  return G_SOURCE_REMOVE;
}

void g_io_module_load(GIOModule *module) {
  g_type_module_use(G_TYPE_MODULE(module)); /* stay loaded */
  g_timeout_add(500, attach, NULL);
}

void g_io_module_unload(GIOModule *module) {}
