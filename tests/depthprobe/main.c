/*
 * depthprobe: prueba el Depth Contract v1 con libobs y obs-shaderfilter reales, sin la interfaz.
 * Una fuente de color con el filtro de shader se dibuja en una textura y se lee de vuelta.
 *
 * Uso: depthprobe [-gl | -d3d] [-v] <obs-dir> <depth_test.shader> <carpeta de mapas>
 */

#include <obs.h>
#include <util/base.h>
#include <util/dstr.h>
#include <util/platform.h>
#include <util/threading.h>

#ifndef _WIN32
#include <obs-nix-platform.h>
#include <X11/Xlib.h>
#endif

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

static struct dstr captured = {0};
static bool verbose = false;
static bool set_size = true; // -nosize: no fija depth_size (prueba el camino del filtro del hardware)

static void log_handler(int level, const char *fmt, va_list args, void *param)
{
	(void)param;
	char buf[8192];
	vsnprintf(buf, sizeof(buf), fmt, args);
	if (verbose)
		fprintf(stderr, "  [log] %s\n", buf);
	if (level <= LOG_WARNING) {
		dstr_cat(&captured, buf);
		dstr_cat(&captured, "\n");
	}
}

static volatile long ticks;
static void on_tick(void *param, float seconds)
{
	(void)param;
	(void)seconds;
	os_atomic_inc_long(&ticks);
}

static void wait_ticks(long n)
{
	long t0 = os_atomic_load_long(&ticks);
	for (int i = 0; i < 200 && os_atomic_load_long(&ticks) - t0 < n; i++)
		os_sleep_ms(10);
}

// OBS 33: los plugins incluidos están en core/<nombre>/, los de terceros en obs-plugins/64bit/
static bool load_module(const char *obs_dir, const char *name)
{
	struct dstr bin = {0}, data = {0};
#ifdef _WIN32
	dstr_printf(&bin, "%s/core/%s/%s.dll", obs_dir, name, name);
	if (!os_file_exists(bin.array))
		dstr_printf(&bin, "%s/obs-plugins/64bit/%s.dll", obs_dir, name);
	dstr_printf(&data, "%s/data/obs-plugins/%s/", obs_dir, name);
#else
	// Linux: los incluidos en obs-modules/core, los de terceros en obs-plugins
	dstr_printf(&bin, "%s/lib/x86_64-linux-gnu/obs-modules/core/%s.so", obs_dir, name);
	dstr_printf(&data, "%s/share/obs/obs-modules/core/%s/", obs_dir, name);
	if (!os_file_exists(bin.array)) {
		dstr_printf(&bin, "%s/lib/x86_64-linux-gnu/obs-plugins/%s.so", obs_dir, name);
		dstr_printf(&data, "%s/share/obs/obs-plugins/%s/", obs_dir, name);
	}
#endif
	obs_module_t *mod = NULL;
	bool ok = obs_open_module(&mod, bin.array, data.array) == MODULE_SUCCESS && obs_init_module(mod);
	dstr_free(&bin);
	dstr_free(&data);
	return ok;
}

struct counts {
	long r, g, b, total;
	double ms;
};

static obs_source_t *color, *filter;
static uint32_t cur_w, cur_h;

static void setup(const char *shader, const char *map, int mode, uint32_t w, uint32_t h, double t1, double t2,
		  double t3)
{
	if (!color || w != cur_w || h != cur_h) {
		if (color) {
			obs_source_filter_remove(color, filter);
			obs_source_release(color);
		}
		obs_data_t *cs = obs_data_create();
		obs_data_set_int(cs, "color", 0xFFFFFFFF);
		obs_data_set_int(cs, "width", w);
		obs_data_set_int(cs, "height", h);
		color = obs_source_create_private("color_source_v3", "probe-color", cs);
		obs_data_release(cs);
		cur_w = w;
		cur_h = h;
		if (filter)
			obs_source_filter_add(color, filter);
	}
	obs_data_t *s = obs_data_create();
	obs_data_set_bool(s, "from_file", true);
	obs_data_set_string(s, "shader_file_name", shader);
	obs_data_set_string(s, "depth_map", map);
	obs_data_set_int(s, "mode", mode);
	obs_data_set_double(s, "depth_size_0", set_size ? 256.0 : 0.0);
	obs_data_set_double(s, "depth_size_1", set_size ? 256.0 : 0.0);
	obs_data_set_double(s, "t1", t1);
	obs_data_set_double(s, "t2", t2);
	obs_data_set_double(s, "t3", t3);
	obs_data_set_int(s, "layers", 16);
	if (!filter) {
		filter = obs_source_create_private("shader_filter", "probe-filter", s);
		obs_source_filter_add(color, filter);
	} else {
		obs_source_update(filter, s);
	}
	obs_data_release(s);
	wait_ticks(4); // el update de filtros con video se aplica en el siguiente tick
}

static bool render(struct counts *c, int frames)
{
	bool ok = false;
	memset(c, 0, sizeof(*c));
	obs_enter_graphics();
	gs_texrender_t *tr = gs_texrender_create(GS_RGBA, GS_ZS_NONE);
	gs_stagesurf_t *stage = gs_stagesurface_create(cur_w, cur_h, GS_RGBA);
	uint64_t t0 = os_gettime_ns();
	for (int f = 0; f < frames; f++) {
		gs_texrender_reset(tr);
		if (!gs_texrender_begin(tr, cur_w, cur_h))
			goto done;
		struct vec4 zero;
		vec4_zero(&zero);
		gs_clear(GS_CLEAR_COLOR, &zero, 0.0f, 0);
		gs_ortho(0.0f, (float)cur_w, 0.0f, (float)cur_h, -100.0f, 100.0f);
		gs_blend_state_push();
		gs_blend_function(GS_BLEND_ONE, GS_BLEND_ZERO);
		obs_source_video_render(color);
		gs_blend_state_pop();
		gs_texrender_end(tr);
		gs_stage_texture(stage, gs_texrender_get_texture(tr));
		uint8_t *data;
		uint32_t linesize;
		if (!gs_stagesurface_map(stage, &data, &linesize))
			goto done;
		if (f == frames - 1) {
			for (uint32_t y = 0; y < cur_h; y++) {
				const uint8_t *row = data + (size_t)y * linesize;
				for (uint32_t x = 0; x < cur_w; x++) {
					const uint8_t *p = row + x * 4;
					c->r += p[0] > 127;
					c->g += p[1] > 127;
					c->b += p[2] > 127;
					c->total++;
				}
			}
		}
		gs_stagesurface_unmap(stage);
	}
	c->ms = (double)(os_gettime_ns() - t0) / 1e6 / frames;
	ok = true;
done:
	gs_stagesurface_destroy(stage);
	gs_texrender_destroy(tr);
	obs_leave_graphics();
	return ok;
}

static const char *last_error(void)
{
	static char buf[4096];
	obs_data_t *s = obs_source_get_settings(filter);
	snprintf(buf, sizeof(buf), "%s", obs_data_get_string(s, "last_error"));
	obs_data_release(s);
	return buf;
}

int main(int argc, char **argv)
{
	const char *module_name = "libobs-d3d11";
	int first = 1;
	for (; first < argc && argv[first][0] == '-'; first++) {
		if (strcmp(argv[first], "-gl") == 0)
			module_name = "libobs-opengl";
		else if (strcmp(argv[first], "-d3d") == 0)
			module_name = "libobs-d3d11";
		else if (strcmp(argv[first], "-v") == 0)
			verbose = true;
		else if (strcmp(argv[first], "-nosize") == 0)
			set_size = false;
	}
	if (argc - first < 3) {
		fprintf(stderr, "uso: depthprobe [-gl | -d3d] [-v] [-nosize] <obs-dir> <shader> <maps-dir>\n");
		return 255;
	}
	const char *obs_dir = argv[first];
	const char *shader = argv[first + 1];
	const char *maps = argv[first + 2];

	base_set_log_handler(log_handler, NULL);
#ifndef _WIN32
	// libobs-opengl en Linux necesita una pantalla X11 (en WSL la da WSLg)
	Display *display = XOpenDisplay(NULL);
	if (!display) {
		fprintf(stderr, "no hay pantalla X11 (DISPLAY)\n");
		return 255;
	}
	obs_set_nix_platform(OBS_NIX_PLATFORM_X11_EGL);
	obs_set_nix_platform_display(display);
	module_name = "libobs-opengl";
#endif
	if (!obs_startup("en-US", NULL, NULL))
		return 255;
	struct dstr p = {0};
	struct dstr gfx = {0};
#ifdef _WIN32
	dstr_printf(&p, "%s/data/libobs/", obs_dir);
	dstr_printf(&gfx, "%s/bin/64bit/%s", obs_dir, module_name);
#else
	dstr_printf(&p, "%s/share/obs/libobs/", obs_dir);
	dstr_copy(&gfx, module_name); // dlopen lo encuentra en las rutas del sistema
#endif
	obs_add_data_path(p.array);

	struct obs_video_info ovi = {0};
	ovi.graphics_module = gfx.array;
	ovi.fps_num = 60;
	ovi.fps_den = 1;
	ovi.base_width = ovi.output_width = 640;
	ovi.base_height = ovi.output_height = 360;
	ovi.output_format = VIDEO_FORMAT_NV12;
	ovi.colorspace = VIDEO_CS_709;
	ovi.range = VIDEO_RANGE_PARTIAL;
	ovi.gpu_conversion = true;
	ovi.scale_type = OBS_SCALE_BICUBIC;
	if (obs_reset_video(&ovi) != OBS_VIDEO_SUCCESS) {
		fprintf(stderr, "obs_reset_video falló\n%s", captured.array ? captured.array : "");
		return 255;
	}
	obs_add_tick_callback(on_tick, NULL);
	if (!load_module(obs_dir, "image-source") || !load_module(obs_dir, "obs-shaderfilter")) {
		fprintf(stderr, "no se pudieron cargar image-source / obs-shaderfilter\n");
		return 255;
	}

	obs_enter_graphics();
	const char *api = gs_get_device_type() == GS_DEVICE_OPENGL ? "OpenGL" : "Direct3D 11";	obs_leave_graphics();
	printf("OBS %s, %s\n", obs_get_version_string(), api);

	const double any = 0.5 / 65535.0;
	struct {
		const char *label, *map;
		int mode;
		double t1, t2, t3;
	} tests[] = {
		{"V2 Load, bytes exactos", "bytes.depth.png", 0, any, 1e-3, 1e-2},
		{"V3 Sample Point, centro de texel", "bytes.depth.png", 1, any, 1e-3, 1e-2},
		{"Bilineal manual en el centro = texel", "bytes.depth.png", 4, any, 1e-3, 1e-2},
		{"Control: alfa 254", "bytes-alpha254.depth.png", 0, any, 1e-3, 1e-2},
		{"Control: alfa 128 (debe fallar)", "bytes-alpha128.depth.png", 0, any, 1e-3, 1e-2},
		{"PNG con gAMA + sRGB", "bytes-gamma.depth.png", 0, any, 1e-3, 1e-2},
		{"V1 PNG 16 bits nativo (R)", "bytes-native16.png", 3, any, 1e-3, 1e-2},
		{"Lineal HW vs manual, ruido", "noise.depth.png", 2, any, 1e-3, 1e-2},
		{"Lineal HW vs manual, suave", "smooth.depth.png", 2, 1e-5, 1e-4, 1e-3},
		{"Lineal HW vs manual, bytes (lineal)", "bytes.depth.png", 2, any, 1e-3, 1e-2},
	};

	struct dstr map = {0};
	for (size_t i = 0; i < sizeof(tests) / sizeof(tests[0]); i++) {
		dstr_printf(&map, "%s/%s", maps, tests[i].map);
		setup(shader, map.array, tests[i].mode, 256, 256, tests[i].t1, tests[i].t2, tests[i].t3);
		struct counts c;
		if (!render(&c, 1)) {
			printf("  %-40s  render falló\n", tests[i].label);
			continue;
		}
		const char *err = last_error();
		printf("  %-40s  >%.1e: %6ld  >%.0e: %6ld  >%.0e: %6ld  de %ld%s%s\n", tests[i].label, tests[i].t1, c.r,
		       tests[i].t2, c.g, tests[i].t3, c.b, c.total, *err ? "  ERROR: " : "", err);
	}

	// V4: costo de 16 capas a 1920x1080
	dstr_printf(&map, "%s/smooth.depth.png", maps);
	const char *names[] = {"1 Load por píxel (base)", "16 capas, bilineal manual", "16 capas, lineal HW"};
	const int modes[] = {0, 10, 11};
	for (int k = 0; k < 2; k++) { // la primera vuelta calienta
		for (int i = 0; i < 3; i++) {
			setup(shader, map.array, modes[i], 1920, 1080, any, 1e-3, 1e-2);
			struct counts c;
			render(&c, 120);
			if (k == 1)
				printf("  V4 %-34s  %.3f ms/cuadro (incluye leer de vuelta)\n", names[i], c.ms);
		}
	}

	if (filter) {
		obs_source_filter_remove(color, filter);
		obs_source_release(filter);
	}
	obs_source_release(color);
	dstr_free(&map);
	obs_remove_tick_callback(on_tick, NULL);
	obs_shutdown();
	return 0;
}
