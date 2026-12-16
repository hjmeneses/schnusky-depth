/*
 * framegrab: dibuja una foto con un filtro de obs-shaderfilter (libobs real, sin interfaz) y guarda
 * cuadros como BMP de 32 bits, para revisar un shader del Depth Contract a ojo.
 *
 * Uso: framegrab [-gl | -d3d] <obs-dir> <foto> <shader> <salida-prefijo> [n=3] [clave=valor ...]
 *   - clave=valor va a los ajustes del filtro: números, true/false o texto (p. ej. depth_map=...).
 *   - Guarda <prefijo>-0.bmp ... cada 0.5 s de reloj real (elapsed_time avanza solo).
 *   - Motor de profundidad (schnusky-depth-engine): engine=<dll> engine_data=<carpeta data> engine_click=<botón>
 *     engine_model=<.onnx> config=<carpeta de config de módulos>. Pone el filtro "Profundidad
 *     automática" en la foto y espera a que llene depth_map del shader antes de capturar.
 *   - Otro filtro: filter=<id> mod=<dll> mod_data=<carpeta data> mapkey=<clave del mapa>. Con
 *     filter distinto de shader_filter, <shader> se ignora (pon "-").
 *   - Fuente de imagen con nombre, para parámetros de textura con widget_type = "source":
 *     src=<nombre>=<imagen> (p. ej. src=texto=titulo.png text_layer_source=texto). Se puede repetir.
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
#include <stdlib.h>
#include <string.h>

static void log_handler(int level, const char *fmt, va_list args, void *param)
{
	(void)param;
	if (level > LOG_WARNING && !getenv("FRAMEGRAB_VERBOSE"))
		return;
	char buf[8192];
	vsnprintf(buf, sizeof(buf), fmt, args);
	if (!strstr(buf, "text for module"))
		fprintf(stderr, "  [log] %s\n", buf);
}

static bool load_module(const char *obs_dir, const char *name)
{
	struct dstr bin = {0}, data = {0};
#ifdef _WIN32
	dstr_printf(&bin, "%s/core/%s/%s.dll", obs_dir, name, name);
	if (!os_file_exists(bin.array))
		dstr_printf(&bin, "%s/obs-plugins/64bit/%s.dll", obs_dir, name);
	dstr_printf(&data, "%s/data/obs-plugins/%s/", obs_dir, name);
#else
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

static void put_setting(obs_data_t *s, const char *kv)
{
	const char *eq = strchr(kv, '=');
	if (!eq)
		return;
	struct dstr key = {0};
	dstr_ncopy(&key, kv, eq - kv);
	const char *v = eq + 1;
	char *end = NULL;
	double num = strtod(v, &end);
	if (strcmp(v, "true") == 0 || strcmp(v, "false") == 0)
		obs_data_set_bool(s, key.array, v[0] == 't');
	else if (end && *end == 0 && end != v)
		obs_data_set_double(s, key.array, num);
	else
		obs_data_set_string(s, key.array, v);
	dstr_free(&key);
}

static bool save_bmp(const char *path, const uint8_t *data, uint32_t linesize, uint32_t w, uint32_t h)
{
	FILE *f = fopen(path, "wb");
	if (!f)
		return false;
	uint32_t img = w * h * 4;
	uint8_t hdr[54] = {'B', 'M'};
	uint32_t v;
	v = 54 + img;
	memcpy(hdr + 2, &v, 4);
	v = 54;
	memcpy(hdr + 10, &v, 4);
	v = 40;
	memcpy(hdr + 14, &v, 4);
	memcpy(hdr + 18, &w, 4);
	int32_t neg = -(int32_t)h; // de arriba hacia abajo
	memcpy(hdr + 22, &neg, 4);
	hdr[26] = 1;
	hdr[28] = 32;
	memcpy(hdr + 34, &img, 4);
	fwrite(hdr, 1, 54, f);
	uint8_t *row = malloc(w * 4);
	for (uint32_t y = 0; y < h; y++) {
		const uint8_t *p = data + (size_t)y * linesize;
		for (uint32_t x = 0; x < w; x++) { // RGBA → BGRA
			row[x * 4 + 0] = p[x * 4 + 2];
			row[x * 4 + 1] = p[x * 4 + 1];
			row[x * 4 + 2] = p[x * 4 + 0];
			row[x * 4 + 3] = p[x * 4 + 3];
		}
		fwrite(row, 1, w * 4, f);
	}
	free(row);
	fclose(f);
	return true;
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
	}
	if (argc - first < 4) {
		fprintf(stderr, "uso: framegrab [-gl | -d3d] <obs-dir> <foto> <shader> <prefijo> [n=3] [clave=valor ...]\n");
		return 255;
	}
	const char *obs_dir = argv[first];
	const char *photo = argv[first + 1];
	const char *shader = argv[first + 2];
	const char *prefix = argv[first + 3];

	base_set_log_handler(log_handler, NULL);
#ifndef _WIN32
	Display *display = XOpenDisplay(NULL);
	if (!display) {
		fprintf(stderr, "no hay pantalla X11 (DISPLAY)\n");
		return 255;
	}
	obs_set_nix_platform(OBS_NIX_PLATFORM_X11_EGL);
	obs_set_nix_platform_display(display);
	module_name = "libobs-opengl";
#endif
	const char *engine = NULL, *engine_data = NULL, *engine_model = NULL, *engine_click = NULL, *config = NULL;
	const char *filter_id = "shader_filter", *mod_bin = NULL, *mod_data = NULL, *mapkey = "depth_map";
	for (int i = first + 4; i < argc; i++) {
		if (strncmp(argv[i], "engine=", 7) == 0)
			engine = argv[i] + 7;
		else if (strncmp(argv[i], "engine_data=", 12) == 0)
			engine_data = argv[i] + 12;
		else if (strncmp(argv[i], "engine_model=", 13) == 0)
			engine_model = argv[i] + 13;
		else if (strncmp(argv[i], "engine_click=", 13) == 0)
			engine_click = argv[i] + 13;
		else if (strncmp(argv[i], "config=", 7) == 0)
			config = argv[i] + 7;
		else if (strncmp(argv[i], "filter=", 7) == 0)
			filter_id = argv[i] + 7;
		else if (strncmp(argv[i], "mod=", 4) == 0)
			mod_bin = argv[i] + 4;
		else if (strncmp(argv[i], "mod_data=", 9) == 0)
			mod_data = argv[i] + 9;
		else if (strncmp(argv[i], "mapkey=", 7) == 0)
			mapkey = argv[i] + 7;
	}
	obs_source_t *named[8] = {0};
	int named_count = 0;
	if (!obs_startup("en-US", config, NULL))
		return 255;
	struct dstr p = {0}, gfx = {0};
#ifdef _WIN32
	dstr_printf(&p, "%s/data/libobs/", obs_dir);
	dstr_printf(&gfx, "%s/bin/64bit/%s", obs_dir, module_name);
#else
	dstr_printf(&p, "%s/share/obs/libobs/", obs_dir);
	dstr_copy(&gfx, module_name);
#endif
	obs_add_data_path(p.array);

	struct obs_video_info ovi = {0};
	ovi.graphics_module = gfx.array;
	ovi.fps_num = 30;
	ovi.fps_den = 1;
	ovi.base_width = ovi.output_width = 1280;
	ovi.base_height = ovi.output_height = 720;
	ovi.output_format = VIDEO_FORMAT_NV12;
	ovi.colorspace = VIDEO_CS_709;
	ovi.range = VIDEO_RANGE_PARTIAL;
	ovi.gpu_conversion = true;
	ovi.scale_type = OBS_SCALE_BICUBIC;
	if (obs_reset_video(&ovi) != OBS_VIDEO_SUCCESS) {
		fprintf(stderr, "obs_reset_video falló\n");
		return 255;
	}
	if (!load_module(obs_dir, "image-source") || !load_module(obs_dir, "obs-shaderfilter")) {
		fprintf(stderr, "no se pudieron cargar image-source / obs-shaderfilter\n");
		return 255;
	}
	if (mod_bin) {
		obs_module_t *m = NULL;
		if (obs_open_module(&m, mod_bin, mod_data) != MODULE_SUCCESS || !obs_init_module(m)) {
			fprintf(stderr, "no se pudo cargar %s\n", mod_bin);
			return 255;
		}
	}

	// Fuentes con nombre (públicas): obs-shaderfilter las busca por nombre
	for (int i = first + 4; i < argc && named_count < 8; i++) {
		if (strncmp(argv[i], "src=", 4) != 0)
			continue;
		const char *eq = strchr(argv[i] + 4, '=');
		if (!eq)
			continue;
		struct dstr name = {0};
		dstr_ncopy(&name, argv[i] + 4, eq - (argv[i] + 4));
		obs_data_t *ns = obs_data_create();
		obs_data_set_string(ns, "file", eq + 1);
		named[named_count++] = obs_source_create("image_source", name.array, ns, NULL);
		obs_data_release(ns);
		dstr_free(&name);
	}

	obs_data_t *is = obs_data_create();
	obs_data_set_string(is, "file", photo);
	obs_source_t *img = obs_source_create_private("image_source", "grab-image", is);
	obs_data_release(is);

	int frames = 3;
	obs_data_t *fs = obs_data_create();
	if (strcmp(filter_id, "shader_filter") == 0) {
		obs_data_set_bool(fs, "from_file", true);
		obs_data_set_string(fs, "shader_file_name", shader);
	}
	for (int i = first + 4; i < argc; i++) {
		if (strncmp(argv[i], "n=", 2) == 0)
			frames = atoi(argv[i] + 2);
		else if (strncmp(argv[i], "engine", 6) == 0 || strncmp(argv[i], "config=", 7) == 0 ||
			 strncmp(argv[i], "filter=", 7) == 0 || strncmp(argv[i], "mod=", 4) == 0 ||
			 strncmp(argv[i], "mod_data=", 9) == 0 || strncmp(argv[i], "mapkey=", 7) == 0 ||
			 strncmp(argv[i], "src=", 4) == 0)
			continue;
		else
			put_setting(fs, argv[i]);
	}
	obs_source_t *filter = obs_source_create_private(filter_id, "grab-filter", fs);
	obs_data_release(fs);
	obs_source_filter_add(img, filter);

	obs_source_t *eng = NULL;
	if (engine) {
		obs_module_t *mod = NULL;
		if (obs_open_module(&mod, engine, engine_data) != MODULE_SUCCESS || !obs_init_module(mod)) {
			fprintf(stderr, "no se pudo cargar el motor %s\n", engine);
			return 255;
		}
		obs_data_t *es = obs_data_create();
		if (engine_model)
			obs_data_set_string(es, "model_path", engine_model);
		eng = obs_source_create_private("schnusky_depth_engine", "grab-engine", es);
		obs_data_release(es);
		obs_source_filter_add(img, eng);
		if (engine_click) {
			// Pulsa un botón de las propiedades del motor (p. ej. download)
			obs_properties_t *props = obs_source_properties(eng);
			obs_property_t *b = obs_properties_get(props, engine_click);
			printf("motor: botón %s %s\n", engine_click, b ? "pulsado" : "no está");
			if (b)
				obs_property_button_clicked(b, eng);
			obs_properties_destroy(props);
		}
		uint64_t t0 = os_gettime_ns();
		const char *map = "";
		obs_data_t *ss = NULL;
		for (int i = 0; i < (engine_click ? 6000 : 1200); i++) { // hasta 120 s (600 s si descarga)
			os_sleep_ms(100);
			ss = obs_source_get_settings(filter);
			map = obs_data_get_string(ss, mapkey);
			if (map && *map)
				break;
			obs_data_release(ss);
			ss = NULL;
		}
		if (ss) {
			printf("motor: depth_map = %s, depth_size = %.0f x %.0f, a los %.1f s\n", map,
			       obs_data_get_double(ss, "depth_size_0"), obs_data_get_double(ss, "depth_size_1"),
			       (os_gettime_ns() - t0) / 1e9);
			obs_data_release(ss);
		} else {
			printf("motor: el shader no recibió el mapa en 120 s\n");
		}
		os_sleep_ms(500); // que el shader cargue la textura nueva
	}

	// La imagen se carga y el efecto se compila en los primeros ticks
	for (int i = 0; i < 250 && obs_source_get_width(img) == 0; i++)
		os_sleep_ms(20);
	os_sleep_ms(300);

	obs_data_t *st = obs_source_get_settings(filter);
	const char *err = obs_data_get_string(st, "last_error");
	if (err && *err)
		fprintf(stderr, "ERROR del filtro: %s\n", err);
	obs_data_release(st);

	uint32_t w = obs_source_get_width(img), h = obs_source_get_height(img);
	printf("%s: %ux%u\n", photo, w, h);
	int rc = 0;
	for (int f = 0; f < frames; f++) {
		if (f)
			os_sleep_ms(500);
		obs_enter_graphics();
		gs_texrender_t *tr = gs_texrender_create(GS_RGBA, GS_ZS_NONE);
		gs_stagesurf_t *stage = gs_stagesurface_create(w, h, GS_RGBA);
		if (gs_texrender_begin(tr, w, h)) {
			struct vec4 zero;
			vec4_zero(&zero);
			gs_clear(GS_CLEAR_COLOR, &zero, 0.0f, 0);
			gs_ortho(0.0f, (float)w, 0.0f, (float)h, -100.0f, 100.0f);
			gs_blend_state_push();
			gs_blend_function(GS_BLEND_ONE, GS_BLEND_ZERO);
			obs_source_video_render(img);
			gs_blend_state_pop();
			gs_texrender_end(tr);
			gs_stage_texture(stage, gs_texrender_get_texture(tr));
			uint8_t *data;
			uint32_t linesize;
			if (gs_stagesurface_map(stage, &data, &linesize)) {
				struct dstr out = {0};
				dstr_printf(&out, "%s-%d.bmp", prefix, f);
				if (save_bmp(out.array, data, linesize, w, h))
					printf("  %s\n", out.array);
				else
					rc = 1;
				dstr_free(&out);
				gs_stagesurface_unmap(stage);
			}
		}
		gs_stagesurface_destroy(stage);
		gs_texrender_destroy(tr);
		obs_leave_graphics();
	}

	if (eng) {
		obs_source_filter_remove(img, eng);
		obs_source_release(eng);
	}
	obs_source_filter_remove(img, filter);
	obs_source_release(filter);
	obs_source_release(img);
	for (int i = 0; i < named_count; i++) {
		obs_source_remove(named[i]);
		obs_source_release(named[i]);
	}
	obs_shutdown();
	return rc;
}
