// Lluvia digital: columnas de caracteres que caen, como la lluvia de codigo verde clasica, o una
// lluvia que revela la imagen que hay debajo.
// Para OBS Studio (plugin obs-shaderfilter): Filtros → + → User-defined shader → Load shader text
// from file. En Lluvia clasica sobre una fuente de color negra se ve solo la lluvia.
//
// Como funciona (sin estado, todo se calcula cada cuadro):
//   - La imagen se divide en celdas. Cada celda dibuja un caracter: los glifos de la pelicula (de
//     Rezmason/matrix, MIT), katakana de medio ancho (varios en espejo) y numeros de Noto Sans JP
//     (OFL), todos guardados abajo como mapas de bits, o trazos al azar sobre una rejilla de 3x4.
//   - Cada columna tiene dos gotas con su propia velocidad y separacion. La cabeza baja de celda en
//     celda casi blanca, como fosforo recien encendido, y la estela se vuelve verde y se apaga.
//   - Hasta tres capas de profundidad: las de atras son mas chicas, lentas, tenues y desenfocadas.
//   - Los caracteres cambian solos de vez en cuando; en la cabeza cambian mucho mas rapido.
//
// Con profundidad (Depth Contract v1, ../include/depth_contract.effect):
//   - Elegir en "Mapa de profundidad" el archivo foto.depth.png que va junto a la foto.
//   - Cada capa de lluvia tiene una profundidad (0 = lejos, 1 = cerca). Donde la escena esta mas
//     cerca que la capa, la escena la tapa: la lluvia pasa por detras de lo que esta delante.
//   - Lo que queda delante de todas las capas se ve con su brillo normal, fuera de la lluvia.
//   - Modo "Por bandas" (estilo Libre): la escena se reparte en 2 a 5 bandas segun su profundidad y
//     cada banda tiene su propia lluvia: grande, rapida y brillante cerca; chica, lenta, tenue y
//     desenfocada lejos. La lluvia queda pegada a la escena. Los estilos de pelicula usan oclusion.
//   - El include solo funciona con "Load shader text from file", y este archivo debe quedar junto a
//     la carpeta include/ (ruta relativa).
#include "../include/depth_contract.effect"

uniform int mode<
    string label = "Modo";
    string widget_type = "select";
    int    option_0_value = 0; string option_0_label = "Lluvia clasica";
    int    option_1_value = 1; string option_1_label = "Revela la imagen";
> = 0;

uniform int style<
    string label = "Estilo";
    string widget_type = "select";
    int    option_0_value = 0; string option_0_label = "Pelicula 1999 (titulos de apertura)";
    int    option_1_value = 1; string option_1_label = "Pelicula 2003 (Reloaded / Revolutions)";
    int    option_2_value = 2; string option_2_label = "Libre (usa los ajustes de abajo)";
> = 0;

uniform float film_scale<
    string label = "Pelicula: tamano de los caracteres (1 = como en la pelicula)";
    string widget_type = "slider";
    float minimum = 0.5; float maximum = 3.0; float step = 0.05;
> = 1.0;

uniform float film_speed<
    string label = "Pelicula: velocidad (1 = como en la pelicula)";
    string widget_type = "slider";
    float minimum = 0.1; float maximum = 3.0; float step = 0.05;
> = 1.0;

uniform float film_bloom<
    string label = "Pelicula: resplandor (1 = como en la pelicula)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 2.0; float step = 0.05;
> = 1.0;

uniform bool film_ripples<
    string label = "Pelicula 1999: ondas en caja";
> = true;

uniform int charset<
    string label = "Caracteres";
    string widget_type = "select";
    int    option_0_value = 0; string option_0_label = "Katakana y numeros";
    int    option_1_value = 1; string option_1_label = "Solo katakana";
    int    option_2_value = 2; string option_2_label = "Solo numeros";
    int    option_3_value = 3; string option_3_label = "Trazos al azar";
    int    option_4_value = 4; string option_4_label = "Pelicula (glifos de Rezmason/matrix)";
> = 4;

uniform bool mirror<
    string label = "Katakana en espejo (algunos, al azar)";
> = true;

uniform int layers<
    string label = "Capas de profundidad";
    string widget_type = "slider";
    int minimum = 1; int maximum = 3; int step = 1;
> = 2;

uniform float char_size<
    string label = "Tamano de los caracteres (% del alto)";
    string widget_type = "slider";
    float minimum = 1.0; float maximum = 10.0; float step = 0.1;
> = 2.5;

uniform float speed<
    string label = "Velocidad (celdas por segundo)";
    string widget_type = "slider";
    float minimum = 1.0; float maximum = 40.0; float step = 0.5;
> = 12.0;

uniform float trail<
    string label = "Largo de la estela (celdas)";
    string widget_type = "slider";
    float minimum = 2.0; float maximum = 60.0; float step = 1.0;
> = 18.0;

uniform float density<
    string label = "Densidad de la lluvia";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.6;

uniform int drops<
    string label = "Gotas por columna (mas = lluvia mas tupida)";
    string widget_type = "slider";
    int minimum = 1; int maximum = 8; int step = 1;
> = 2;

uniform float change_rate<
    string label = "Cambio de caracteres (por segundo)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 10.0; float step = 0.1;
> = 1.5;

uniform float stroke<
    string label = "Grosor del trazo";
    string widget_type = "slider";
    float minimum = 0.04; float maximum = 0.3; float step = 0.01;
> = 0.12;

uniform float4 rain_color<
    string label = "Color de la lluvia";
> = {0.2, 1.0, 0.45, 1.0};

uniform float4 head_color<
    string label = "Color de la cabeza";
> = {0.85, 1.0, 0.9, 1.0};

uniform float head_length<
    string label = "Brillo de fosforo de la cabeza (celdas)";
    string widget_type = "slider";
    float minimum = 1.0; float maximum = 8.0; float step = 0.5;
> = 3.0;

uniform float glow<
    string label = "Resplandor";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 2.0; float step = 0.05;
> = 0.8;

uniform float reveal<
    string label = "Revela: 0 = solo los caracteres, 1 = la imagen completa en la estela";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.3;

uniform float base_level<
    string label = "Revela: caracteres siempre visibles (0 = solo donde pasa la lluvia)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.35;

uniform float tint<
    string label = "Revela: tenir la imagen con el color de la lluvia";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.2;

uniform float background<
    string label = "Imagen de fondo (0 = negro, 1 = completa)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.0;

uniform bool transparent_bg<
    string label = "Fondo transparente (solo la lluvia, para ponerla encima de otra cosa)";
> = false;

uniform bool depth_on<
    string label = "Profundidad: usar el mapa";
> = true;

uniform int depth_mode<
    string label = "Profundidad: modo";
    string widget_type = "select";
    int    option_0_value = 0; string option_0_label = "Oclusion (la lluvia pasa entre los objetos)";
    int    option_1_value = 1; string option_1_label = "Por bandas (la lluvia sigue a la escena; estilo Libre)";
> = 0;

uniform int band_count<
    string label = "Bandas: cuantas";
    string widget_type = "slider";
    int minimum = 2; int maximum = 5; int step = 1;
> = 4;

uniform float band_sharp<
    string label = "Bandas: dureza del cambio entre bandas";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 0.95; float step = 0.01;
> = 0.5;

uniform float band_far_size<
    string label = "Bandas: tamano en lo mas lejano (1 = igual que lo cercano)";
    string widget_type = "slider";
    float minimum = 0.2; float maximum = 1.0; float step = 0.01;
> = 0.35;

uniform float band_far_light<
    string label = "Bandas: brillo en lo mas lejano";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.3;

uniform float band_far_blur<
    string label = "Bandas: desenfoque en lo mas lejano";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.6;

uniform float rain_near<
    string label = "Profundidad: capa delantera (0 = lejos, 1 = cerca)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.7;

uniform float rain_far<
    string label = "Profundidad: capa trasera";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.35;

uniform float film_depth<
    string label = "Profundidad: lluvia de la pelicula (estilos 1999 y 2003)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 0.5;

uniform float depth_soft<
    string label = "Profundidad: suavidad del borde";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 0.2; float step = 0.005;
> = 0.03;

uniform float subject_light<
    string label = "Profundidad: brillo de lo que queda delante de la lluvia";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 1.0;

uniform float seed<
    string label = "Variacion (semilla)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 100.0; float step = 1.0;
> = 7.0;

// ---- Mapas de bits ----------------------------------------------------------------------------
// glyphRows: 46 katakana de medio ancho y 10 numeros, de 8x12. filmRows: los 55 glifos clasicos de
// la pelicula, de 12x12. 3 float4 por caracter, una fila por componente, bit 0 = columna izquierda.
// Los genera tools/rain_glyphs.py; no editar a mano.
// @glyphs-begin
void glyphRows(float gi, out float4 r0, out float4 r1, out float4 r2)
{
    if (gi < 28.0) {
        if (gi < 14.0) {
            if (gi < 7.0) {
                if (gi < 3.0) {
                    if (gi < 1.0) {
                        r0 = float4(62.0, 126.0, 96.0, 40.0); r1 = float4(56.0, 24.0, 8.0, 8.0); r2 = float4(12.0, 12.0, 6.0, 0.0);  // ｱ
                    } else {
                        if (gi < 2.0) {
                            r0 = float4(0.0, 96.0, 32.0, 48.0); r1 = float4(24.0, 28.0, 22.0, 16.0); r2 = float4(16.0, 16.0, 16.0, 16.0);  // ｲ
                        } else {
                            r0 = float4(0.0, 24.0, 60.0, 126.0); r1 = float4(102.0, 102.0, 34.0, 32.0); r2 = float4(48.0, 24.0, 24.0, 0.0);  // ｳ
                        }
                    }
                } else {
                    if (gi < 5.0) {
                        if (gi < 4.0) {
                            r0 = float4(0.0, 126.0, 126.0, 24.0); r1 = float4(24.0, 24.0, 24.0, 24.0); r2 = float4(24.0, 126.0, 255.0, 0.0);  // ｴ
                        } else {
                            r0 = float4(16.0, 16.0, 48.0, 126.0); r1 = float4(48.0, 24.0, 24.0, 28.0); r2 = float4(54.0, 50.0, 24.0, 16.0);  // ｵ
                        }
                    } else {
                        if (gi < 6.0) {
                            r0 = float4(8.0, 8.0, 8.0, 126.0); r1 = float4(104.0, 72.0, 72.0, 72.0); r2 = float4(108.0, 100.0, 54.0, 0.0);  // ｶ
                        } else {
                            r0 = float4(8.0, 8.0, 56.0, 62.0); r1 = float4(30.0, 24.0, 120.0, 30.0); r2 = float4(16.0, 16.0, 16.0, 0.0);  // ｷ
                        }
                    }
                }
            } else {
                if (gi < 10.0) {
                    if (gi < 8.0) {
                        r0 = float4(0.0, 24.0, 56.0, 120.0); r1 = float4(44.0, 38.0, 32.0, 48.0); r2 = float4(16.0, 24.0, 12.0, 0.0);  // ｸ
                    } else {
                        if (gi < 9.0) {
                            r0 = float4(0.0, 8.0, 12.0, 124.0); r1 = float4(52.0, 22.0, 18.0, 16.0); r2 = float4(16.0, 24.0, 12.0, 0.0);  // ｹ
                        } else {
                            r0 = float4(126.0, 126.0, 96.0, 96.0); r1 = float4(96.0, 96.0, 96.0, 96.0); r2 = float4(96.0, 126.0, 126.0, 64.0);  // ｺ
                        }
                    }
                } else {
                    if (gi < 12.0) {
                        if (gi < 11.0) {
                            r0 = float4(32.0, 36.0, 36.0, 126.0); r1 = float4(126.0, 36.0, 52.0, 48.0); r2 = float4(48.0, 16.0, 24.0, 0.0);  // ｻ
                        } else {
                            r0 = float4(0.0, 12.0, 8.0, 0.0); r1 = float4(70.0, 100.0, 32.0, 48.0); r2 = float4(16.0, 28.0, 14.0, 0.0);  // ｼ
                        }
                    } else {
                        if (gi < 13.0) {
                            r0 = float4(60.0, 126.0, 32.0, 32.0); r1 = float4(48.0, 16.0, 24.0, 56.0); r2 = float4(44.0, 102.0, 70.0, 0.0);  // ｽ
                        } else {
                            r0 = float4(0.0, 12.0, 12.0, 124.0); r1 = float4(126.0, 46.0, 44.0, 12.0); r2 = float4(12.0, 12.0, 120.0, 48.0);  // ｾ
                        }
                    }
                }
            }
        } else {
            if (gi < 21.0) {
                if (gi < 17.0) {
                    if (gi < 15.0) {
                        r0 = float4(0.0, 98.0, 102.0, 100.0); r1 = float4(100.0, 32.0, 48.0, 48.0); r2 = float4(24.0, 24.0, 12.0, 0.0);  // ｿ
                    } else {
                        if (gi < 16.0) {
                            r0 = float4(0.0, 24.0, 56.0, 120.0); r1 = float4(44.0, 44.0, 56.0, 48.0); r2 = float4(48.0, 24.0, 12.0, 0.0);  // ﾀ
                        } else {
                            r0 = float4(0.0, 60.0, 28.0, 24.0); r1 = float4(24.0, 126.0, 24.0, 24.0); r2 = float4(24.0, 8.0, 12.0, 0.0);  // ﾁ
                        }
                    }
                } else {
                    if (gi < 19.0) {
                        if (gi < 18.0) {
                            r0 = float4(0.0, 74.0, 90.0, 126.0); r1 = float4(102.0, 32.0, 32.0, 48.0); r2 = float4(16.0, 24.0, 12.0, 0.0);  // ﾂ
                        } else {
                            r0 = float4(60.0, 60.0, 0.0, 0.0); r1 = float4(126.0, 24.0, 24.0, 24.0); r2 = float4(8.0, 12.0, 12.0, 0.0);  // ﾃ
                        }
                    } else {
                        if (gi < 20.0) {
                            r0 = float4(4.0, 4.0, 4.0, 4.0); r1 = float4(12.0, 28.0, 60.0, 36.0); r2 = float4(4.0, 4.0, 4.0, 4.0);  // ﾄ
                        } else {
                            r0 = float4(16.0, 24.0, 24.0, 126.0); r1 = float4(126.0, 24.0, 24.0, 24.0); r2 = float4(8.0, 12.0, 12.0, 0.0);  // ﾅ
                        }
                    }
                }
            } else {
                if (gi < 24.0) {
                    if (gi < 22.0) {
                        r0 = float4(0.0, 126.0, 126.0, 0.0); r1 = float4(0.0, 0.0, 0.0, 0.0); r2 = float4(0.0, 255.0, 255.0, 0.0);  // ﾆ
                    } else {
                        if (gi < 23.0) {
                            r0 = float4(60.0, 124.0, 96.0, 32.0); r1 = float4(44.0, 56.0, 56.0, 56.0); r2 = float4(56.0, 108.0, 6.0, 0.0);  // ﾇ
                        } else {
                            r0 = float4(0.0, 24.0, 60.0, 60.0); r1 = float4(48.0, 16.0, 24.0, 126.0); r2 = float4(94.0, 24.0, 24.0, 0.0);  // ﾈ
                        }
                    }
                } else {
                    if (gi < 26.0) {
                        if (gi < 25.0) {
                            r0 = float4(0.0, 96.0, 32.0, 32.0); r1 = float4(48.0, 48.0, 16.0, 24.0); r2 = float4(24.0, 12.0, 6.0, 0.0);  // ﾉ
                        } else {
                            r0 = float4(0.0, 60.0, 44.0, 36.0); r1 = float4(100.0, 100.0, 102.0, 70.0); r2 = float4(70.0, 66.0, 66.0, 0.0);  // ﾊ
                        }
                    } else {
                        if (gi < 27.0) {
                            r0 = float4(4.0, 6.0, 4.0, 52.0); r1 = float4(60.0, 12.0, 4.0, 4.0); r2 = float4(4.0, 4.0, 124.0, 56.0);  // ﾋ
                        } else {
                            r0 = float4(62.0, 126.0, 96.0, 96.0); r1 = float4(32.0, 32.0, 48.0, 48.0); r2 = float4(24.0, 28.0, 12.0, 0.0);  // ﾌ
                        }
                    }
                }
            }
        }
    } else {
        if (gi < 42.0) {
            if (gi < 35.0) {
                if (gi < 31.0) {
                    if (gi < 29.0) {
                        r0 = float4(0.0, 8.0, 28.0, 28.0); r1 = float4(54.0, 54.0, 35.0, 98.0); r2 = float4(64.0, 64.0, 0.0, 0.0);  // ﾍ
                    } else {
                        if (gi < 30.0) {
                            r0 = float4(0.0, 24.0, 24.0, 126.0); r1 = float4(24.0, 24.0, 60.0, 126.0); r2 = float4(90.0, 90.0, 24.0, 8.0);  // ﾎ
                        } else {
                            r0 = float4(126.0, 126.0, 96.0, 96.0); r1 = float4(32.0, 52.0, 28.0, 28.0); r2 = float4(24.0, 16.0, 48.0, 0.0);  // ﾏ
                        }
                    }
                } else {
                    if (gi < 33.0) {
                        if (gi < 32.0) {
                            r0 = float4(0.0, 60.0, 48.0, 0.0); r1 = float4(12.0, 60.0, 48.0, 0.0); r2 = float4(4.0, 28.0, 48.0, 0.0);  // ﾐ
                        } else {
                            r0 = float4(8.0, 8.0, 8.0, 12.0); r1 = float4(12.0, 44.0, 36.0, 36.0); r2 = float4(100.0, 126.0, 70.0, 0.0);  // ﾑ
                        }
                    } else {
                        if (gi < 34.0) {
                            r0 = float4(0.0, 32.0, 32.0, 36.0); r1 = float4(60.0, 24.0, 48.0, 56.0); r2 = float4(104.0, 12.0, 6.0, 0.0);  // ﾒ
                        } else {
                            r0 = float4(60.0, 126.0, 8.0, 8.0); r1 = float4(8.0, 126.0, 12.0, 8.0); r2 = float4(8.0, 8.0, 120.0, 112.0);  // ﾓ
                        }
                    }
                }
            } else {
                if (gi < 38.0) {
                    if (gi < 36.0) {
                        r0 = float4(0.0, 4.0, 108.0, 124.0); r1 = float4(110.0, 40.0, 40.0, 8.0); r2 = float4(8.0, 24.0, 24.0, 0.0);  // ﾔ
                    } else {
                        if (gi < 37.0) {
                            r0 = float4(0.0, 62.0, 126.0, 32.0); r1 = float4(32.0, 32.0, 32.0, 48.0); r2 = float4(48.0, 255.0, 255.0, 0.0);  // ﾕ
                        } else {
                            r0 = float4(60.0, 126.0, 96.0, 96.0); r1 = float4(96.0, 126.0, 96.0, 96.0); r2 = float4(96.0, 126.0, 126.0, 64.0);  // ﾖ
                        }
                    }
                } else {
                    if (gi < 40.0) {
                        if (gi < 39.0) {
                            r0 = float4(60.0, 60.0, 0.0, 0.0); r1 = float4(126.0, 96.0, 32.0, 48.0); r2 = float4(48.0, 24.0, 12.0, 0.0);  // ﾗ
                        } else {
                            r0 = float4(36.0, 36.0, 36.0, 36.0); r1 = float4(36.0, 36.0, 36.0, 32.0); r2 = float4(48.0, 16.0, 24.0, 0.0);  // ﾘ
                        }
                    } else {
                        if (gi < 41.0) {
                            r0 = float4(20.0, 20.0, 20.0, 20.0); r1 = float4(20.0, 20.0, 84.0, 84.0); r2 = float4(118.0, 50.0, 50.0, 0.0);  // ﾙ
                        } else {
                            r0 = float4(0.0, 6.0, 6.0, 6.0); r1 = float4(6.0, 70.0, 102.0, 54.0); r2 = float4(22.0, 30.0, 14.0, 0.0);  // ﾚ
                        }
                    }
                }
            }
        } else {
            if (gi < 49.0) {
                if (gi < 45.0) {
                    if (gi < 43.0) {
                        r0 = float4(126.0, 126.0, 102.0, 66.0); r1 = float4(66.0, 66.0, 66.0, 66.0); r2 = float4(66.0, 126.0, 126.0, 66.0);  // ﾛ
                    } else {
                        if (gi < 44.0) {
                            r0 = float4(62.0, 126.0, 102.0, 102.0); r1 = float4(102.0, 98.0, 32.0, 48.0); r2 = float4(48.0, 24.0, 12.0, 0.0);  // ﾜ
                        } else {
                            r0 = float4(60.0, 126.0, 96.0, 32.0); r1 = float4(62.0, 62.0, 48.0, 48.0); r2 = float4(16.0, 24.0, 12.0, 0.0);  // ｦ
                        }
                    }
                } else {
                    if (gi < 47.0) {
                        if (gi < 46.0) {
                            r0 = float4(0.0, 6.0, 4.0, 76.0); r1 = float4(96.0, 96.0, 48.0, 48.0); r2 = float4(24.0, 12.0, 6.0, 0.0);  // ﾝ
                        } else {
                            r0 = float4(24.0, 60.0, 102.0, 102.0); r1 = float4(195.0, 195.0, 195.0, 67.0); r2 = float4(102.0, 102.0, 60.0, 24.0);  // 0
                        }
                    } else {
                        if (gi < 48.0) {
                            r0 = float4(24.0, 30.0, 28.0, 24.0); r1 = float4(24.0, 24.0, 24.0, 24.0); r2 = float4(24.0, 24.0, 126.0, 126.0);  // 1
                        } else {
                            r0 = float4(24.0, 62.0, 98.0, 96.0); r1 = float4(96.0, 96.0, 48.0, 56.0); r2 = float4(28.0, 14.0, 254.0, 126.0);  // 2
                        }
                    }
                }
            } else {
                if (gi < 52.0) {
                    if (gi < 50.0) {
                        r0 = float4(24.0, 126.0, 98.0, 96.0); r1 = float4(96.0, 56.0, 120.0, 96.0); r2 = float4(192.0, 98.0, 126.0, 24.0);  // 3
                    } else {
                        if (gi < 51.0) {
                            r0 = float4(0.0, 48.0, 56.0, 56.0); r1 = float4(44.0, 38.0, 38.0, 255.0); r2 = float4(112.0, 32.0, 32.0, 0.0);  // 4
                        } else {
                            r0 = float4(124.0, 126.0, 6.0, 6.0); r1 = float4(62.0, 126.0, 96.0, 192.0); r2 = float4(192.0, 98.0, 62.0, 0.0);  // 5
                        }
                    }
                } else {
                    if (gi < 54.0) {
                        if (gi < 53.0) {
                            r0 = float4(48.0, 124.0, 70.0, 6.0); r1 = float4(2.0, 127.0, 103.0, 194.0); r2 = float4(198.0, 102.0, 124.0, 24.0);  // 6
                        } else {
                            r0 = float4(126.0, 255.0, 96.0, 48.0); r1 = float4(48.0, 16.0, 24.0, 24.0); r2 = float4(24.0, 24.0, 24.0, 8.0);  // 7
                        }
                    } else {
                        if (gi < 55.0) {
                            r0 = float4(24.0, 126.0, 102.0, 102.0); r1 = float4(102.0, 60.0, 126.0, 98.0); r2 = float4(195.0, 102.0, 126.0, 24.0);  // 8
                        } else {
                            r0 = float4(24.0, 62.0, 102.0, 99.0); r1 = float4(195.0, 230.0, 254.0, 64.0); r2 = float4(96.0, 98.0, 62.0, 12.0);  // 9
                        }
                    }
                }
            }
        }
    }
}

void filmRows(float gi, out float4 r0, out float4 r1, out float4 r2)
{
    if (gi < 27.0) {
        if (gi < 13.0) {
            if (gi < 6.0) {
                if (gi < 3.0) {
                    if (gi < 1.0) {
                        r0 = float4(0.0, 1020.0, 1020.0, 448.0); r1 = float4(1020.0, 2046.0, 448.0, 448.0); r2 = float4(448.0, 254.0, 252.0, 0.0);  // モ
                    } else {
                        if (gi < 2.0) {
                            r0 = float4(0.0, 0.0, 1020.0, 1020.0); r1 = float4(96.0, 96.0, 96.0, 96.0); r2 = float4(1022.0, 2046.0, 0.0, 0.0);  // エ
                        } else {
                            r0 = float4(0.0, 896.0, 2046.0, 2046.0); r1 = float4(398.0, 460.0, 476.0, 504.0); r2 = float4(448.0, 448.0, 2044.0, 0.0);  // ヤ
                        }
                    }
                } else {
                    if (gi < 4.0) {
                        r0 = float4(0.0, 224.0, 1020.0, 2046.0); r1 = float4(224.0, 96.0, 240.0, 2046.0); r2 = float4(112.0, 112.0, 112.0, 0.0);  // キ
                    } else {
                        if (gi < 5.0) {
                            r0 = float4(1020.0, 1020.0, 56.0, 1022.0); r1 = float4(1022.0, 120.0, 120.0, 120.0); r2 = float4(248.0, 472.0, 920.0, 24.0);  // オ
                        } else {
                            r0 = float4(0.0, 448.0, 1020.0, 1022.0); r1 = float4(462.0, 462.0, 462.0, 462.0); r2 = float4(398.0, 958.0, 1596.0, 0.0);  // カ
                        }
                    }
                }
            } else {
                if (gi < 9.0) {
                    if (gi < 7.0) {
                        r0 = float4(0.0, 2046.0, 1920.0, 1920.0); r1 = float4(960.0, 448.0, 480.0, 224.0); r2 = float4(240.0, 240.0, 240.0, 0.0);  // 7
                    } else {
                        if (gi < 8.0) {
                            r0 = float4(1020.0, 1020.0, 448.0, 510.0); r1 = float4(510.0, 952.0, 1848.0, 56.0); r2 = float4(56.0, 112.0, 480.0, 384.0);  // ケ
                        } else {
                            r0 = float4(0.0, 412.0, 412.0, 1022.0); r1 = float4(2046.0, 476.0, 412.0, 24.0); r2 = float4(56.0, 112.0, 480.0, 0.0);  // サ
                        }
                    }
                } else {
                    if (gi < 11.0) {
                        if (gi < 10.0) {
                            r0 = float4(0.0, 1016.0, 2040.0, 1016.0); r1 = float4(56.0, 56.0, 56.0, 120.0); r2 = float4(252.0, 972.0, 524.0, 0.0);  // ス
                        } else {
                            r0 = float4(0.0, 1022.0, 960.0, 960.0); r1 = float4(480.0, 240.0, 120.0, 60.0); r2 = float4(28.0, 30.0, 2046.0, 0.0);  // z
                        }
                    } else {
                        if (gi < 12.0) {
                            r0 = float4(0.0, 240.0, 240.0, 224.0); r1 = float4(224.0, 224.0, 224.0, 224.0); r2 = float4(224.0, 224.0, 224.0, 0.0);  // 1
                        } else {
                            r0 = float4(0.0, 2046.0, 1920.0, 1920.0); r1 = float4(2040.0, 1020.0, 30.0, 30.0); r2 = float4(30.0, 796.0, 504.0, 0.0);  // 5
                        }
                    }
                }
            }
        } else {
            if (gi < 20.0) {
                if (gi < 16.0) {
                    if (gi < 14.0) {
                        r0 = float4(0.0, 504.0, 796.0, 30.0); r1 = float4(28.0, 60.0, 112.0, 480.0); r2 = float4(896.0, 896.0, 2046.0, 0.0);  // 2
                    } else {
                        if (gi < 15.0) {
                            r0 = float4(0.0, 2046.0, 2046.0, 1542.0); r1 = float4(1542.0, 2046.0, 2046.0, 1542.0); r2 = float4(1542.0, 2046.0, 2046.0, 0.0);  // ヨ
                        } else {
                            r0 = float4(0.0, 508.0, 510.0, 910.0); r1 = float4(782.0, 1758.0, 252.0, 60.0); r2 = float4(56.0, 496.0, 960.0, 0.0);  // タ
                        }
                    }
                } else {
                    if (gi < 18.0) {
                        if (gi < 17.0) {
                            r0 = float4(0.0, 1020.0, 2046.0, 1806.0); r1 = float4(1806.0, 1806.0, 14.0, 28.0); r2 = float4(24.0, 496.0, 384.0, 0.0);  // ワ
                        } else {
                            r0 = float4(0.0, 1984.0, 2016.0, 1968.0); r1 = float4(1944.0, 1932.0, 2046.0, 1920.0); r2 = float4(1920.0, 1920.0, 2046.0, 0.0);  // 4
                        }
                    } else {
                        if (gi < 19.0) {
                            r0 = float4(96.0, 96.0, 2046.0, 2044.0); r1 = float4(28.0, 56.0, 120.0, 1022.0); r2 = float4(2022.0, 96.0, 1020.0, 1020.0);  // ネ
                        } else {
                            r0 = float4(0.0, 1020.0, 1022.0, 30.0); r1 = float4(28.0, 252.0, 252.0, 126.0); r2 = float4(126.0, 992.0, 768.0, 0.0);  // ヌ
                        }
                    }
                }
            } else {
                if (gi < 23.0) {
                    if (gi < 21.0) {
                        r0 = float4(0.0, 56.0, 56.0, 1020.0); r1 = float4(2046.0, 56.0, 48.0, 112.0); r2 = float4(112.0, 480.0, 896.0, 0.0);  // ナ
                    } else {
                        if (gi < 22.0) {
                            r0 = float4(0.0, 504.0, 1020.0, 1950.0); r1 = float4(1950.0, 1950.0, 1022.0, 510.0); r2 = float4(28.0, 124.0, 496.0, 0.0);  // 9
                        } else {
                            r0 = float4(0.0, 504.0, 1020.0, 1950.0); r1 = float4(926.0, 1020.0, 1020.0, 926.0); r2 = float4(1950.0, 1020.0, 504.0, 0.0);  // 8
                        }
                    }
                } else {
                    if (gi < 25.0) {
                        if (gi < 24.0) {
                            r0 = float4(0.0, 768.0, 768.0, 1020.0); r1 = float4(1022.0, 896.0, 896.0, 896.0); r2 = float4(896.0, 1022.0, 508.0, 0.0);  // ヒ
                        } else {
                            r0 = float4(0.0, 504.0, 1020.0, 2014.0); r1 = float4(2014.0, 2046.0, 2046.0, 1982.0); r2 = float4(1950.0, 924.0, 504.0, 0.0);  // 0
                        }
                    } else {
                        if (gi < 26.0) {
                            r0 = float4(64.0, 224.0, 2044.0, 2044.0); r1 = float4(224.0, 1004.0, 1004.0, 1004.0); r2 = float4(1774.0, 1774.0, 2046.0, 0.0);  // ホ
                        } else {
                            r0 = float4(0.0, 1020.0, 2046.0, 14.0); r1 = float4(206.0, 238.0, 252.0, 248.0); r2 = float4(448.0, 896.0, 512.0, 0.0);  // ア
                        }
                    }
                }
            }
        }
    } else {
        if (gi < 41.0) {
            if (gi < 34.0) {
                if (gi < 30.0) {
                    if (gi < 28.0) {
                        r0 = float4(0.0, 508.0, 972.0, 1920.0); r1 = float4(1920.0, 1920.0, 1016.0, 504.0); r2 = float4(240.0, 960.0, 2046.0, 0.0);  // 3
                    } else {
                        if (gi < 29.0) {
                            r0 = float4(1020.0, 1020.0, 96.0, 2046.0); r1 = float4(2046.0, 1806.0, 1806.0, 14.0); r2 = float4(12.0, 28.0, 496.0, 384.0);  // ウ
                        } else {
                            r0 = float4(1020.0, 1020.0, 896.0, 2046.0); r1 = float4(2046.0, 910.0, 908.0, 924.0); r2 = float4(912.0, 960.0, 510.0, 252.0);  // セ
                        }
                    }
                } else {
                    if (gi < 32.0) {
                        if (gi < 31.0) {
                            r0 = float4(0.0, 96.0, 96.0, 96.0); r1 = float4(96.0, 0.0, 96.0, 96.0); r2 = float4(96.0, 96.0, 96.0, 0.0);  // ¦
                        } else {
                            r0 = float4(0.0, 0.0, 240.0, 240.0); r1 = float4(96.0, 0.0, 0.0, 96.0); r2 = float4(240.0, 240.0, 0.0, 0.0);  // :
                        }
                    } else {
                        if (gi < 33.0) {
                            r0 = float4(0.0, 0.0, 0.0, 0.0); r1 = float4(440.0, 504.0, 472.0, 472.0); r2 = float4(0.0, 0.0, 0.0, 0.0);  // "
                        } else {
                            r0 = float4(0.0, 0.0, 0.0, 0.0); r1 = float4(248.0, 0.0, 0.0, 248.0); r2 = float4(0.0, 0.0, 0.0, 0.0);  // ꞊
                        }
                    }
                }
            } else {
                if (gi < 37.0) {
                    if (gi < 35.0) {
                        r0 = float4(0.0, 896.0, 2046.0, 1022.0); r1 = float4(0.0, 1020.0, 1020.0, 0.0); r2 = float4(2032.0, 2046.0, 28.0, 0.0);  // ミ
                    } else {
                        if (gi < 36.0) {
                            r0 = float4(0.0, 1020.0, 1020.0, 0.0); r1 = float4(1022.0, 2046.0, 14.0, 28.0); r2 = float4(60.0, 1008.0, 896.0, 0.0);  // ラ
                        } else {
                            r0 = float4(0.0, 1806.0, 1806.0, 1806.0); r1 = float4(1806.0, 1806.0, 782.0, 28.0); r2 = float4(28.0, 248.0, 992.0, 0.0);  // リ
                        }
                    }
                } else {
                    if (gi < 39.0) {
                        if (gi < 38.0) {
                            r0 = float4(0.0, 0.0, 0.0, 0.0); r1 = float4(0.0, 1950.0, 1950.0, 0.0); r2 = float4(0.0, 0.0, 0.0, 0.0);  // ╌
                        } else {
                            r0 = float4(0.0, 876.0, 878.0, 878.0); r1 = float4(878.0, 878.0, 12.0, 28.0); r2 = float4(56.0, 496.0, 896.0, 0.0);  // ツ
                        }
                    } else {
                        if (gi < 40.0) {
                            r0 = float4(0.0, 1020.0, 2046.0, 0.0); r1 = float4(2046.0, 2046.0, 112.0, 112.0); r2 = float4(96.0, 480.0, 896.0, 0.0);  // テ
                        } else {
                            r0 = float4(0.0, 0.0, 1020.0, 1020.0); r1 = float4(0.0, 0.0, 0.0, 0.0); r2 = float4(1020.0, 2046.0, 0.0, 0.0);  // ニ
                        }
                    }
                }
            }
        } else {
            if (gi < 48.0) {
                if (gi < 44.0) {
                    if (gi < 42.0) {
                        r0 = float4(0.0, 440.0, 408.0, 924.0); r1 = float4(924.0, 924.0, 924.0, 780.0); r2 = float4(1806.0, 1550.0, 14.0, 0.0);  // ハ
                    } else {
                        if (gi < 43.0) {
                            r0 = float4(0.0, 1806.0, 910.0, 910.0); r1 = float4(910.0, 926.0, 28.0, 28.0); r2 = float4(56.0, 240.0, 960.0, 0.0);  // ソ
                        } else {
                            r0 = float4(0.0, 0.0, 0.0, 0.0); r1 = float4(0.0, 240.0, 240.0, 0.0); r2 = float4(0.0, 0.0, 0.0, 0.0);  // ▪
                        }
                    }
                } else {
                    if (gi < 46.0) {
                        if (gi < 45.0) {
                            r0 = float4(0.0, 0.0, 0.0, 0.0); r1 = float4(0.0, 0.0, 0.0, 0.0); r2 = float4(0.0, 0.0, 0.0, 0.0);  // —
                        } else {
                            r0 = float4(0.0, 0.0, 0.0, 448.0); r1 = float4(112.0, 56.0, 56.0, 240.0); r2 = float4(448.0, 0.0, 0.0, 0.0);  // <
                        }
                    } else {
                        if (gi < 47.0) {
                            r0 = float4(0.0, 0.0, 0.0, 56.0); r1 = float4(240.0, 448.0, 448.0, 240.0); r2 = float4(56.0, 0.0, 0.0, 0.0);  // >
                        } else {
                            r0 = float4(0.0, 96.0, 96.0, 96.0); r1 = float4(96.0, 96.0, 96.0, 96.0); r2 = float4(96.0, 96.0, 96.0, 0.0);  // |
                        }
                    }
                }
            } else {
                if (gi < 51.0) {
                    if (gi < 49.0) {
                        r0 = float4(0.0, 0.0, 0.0, 96.0); r1 = float4(96.0, 504.0, 504.0, 96.0); r2 = float4(96.0, 0.0, 0.0, 0.0);  // +
                    } else {
                        if (gi < 50.0) {
                            r0 = float4(0.0, 0.0, 0.0, 96.0); r1 = float4(504.0, 504.0, 504.0, 488.0); r2 = float4(96.0, 0.0, 0.0, 0.0);  // *
                        } else {
                            r0 = float4(0.0, 508.0, 1022.0, 14.0); r1 = float4(6.0, 6.0, 6.0, 6.0); r2 = float4(14.0, 2046.0, 1020.0, 0.0);  // コ
                        }
                    }
                } else {
                    if (gi < 53.0) {
                        if (gi < 52.0) {
                            r0 = float4(0.0, 1984.0, 960.0, 2.0); r1 = float4(1990.0, 1990.0, 12.0, 28.0); r2 = float4(1016.0, 2032.0, 1984.0, 0.0);  // シ
                        } else {
                            r0 = float4(0.0, 0.0, 1020.0, 28.0); r1 = float4(12.0, 268.0, 924.0, 504.0); r2 = float4(496.0, 224.0, 0.0, 0.0);  // マ
                        }
                    } else {
                        if (gi < 54.0) {
                            r0 = float4(0.0, 192.0, 192.0, 448.0); r1 = float4(472.0, 412.0, 924.0, 924.0); r2 = float4(1022.0, 2046.0, 1926.0, 0.0);  // ム
                        } else {
                            r0 = float4(0.0, 24.0, 56.0, 952.0); r1 = float4(504.0, 124.0, 126.0, 118.0); r2 = float4(224.0, 896.0, 512.0, 0.0);  // メ
                        }
                    }
                }
            }
        }
    }
}
// @glyphs-end

// ---- Ruido ------------------------------------------------------------------------------------

float hash21(float2 p)
{
    float3 p3 = frac(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.x + p3.y) * p3.z);
}

float luma(float3 c)
{
    return dot(c, float3(0.299, 0.587, 0.114));
}

// ---- Gotas ------------------------------------------------------------------------------------

// Gota k de la columna col: devuelve (brillo de la estela 0..1, fosforo de la cabeza 0..1).
// rows = celdas a lo alto. El ciclo dura rows + estela + hueco, asi la estela sale completa antes
// de que la gota vuelva a entrar por arriba.
float2 drop(float col, float row, float k, float rows, float t, float v0, float sd)
{
    float h1 = hash21(float2(col * 1.37 + k * 11.0, sd + 3.0));
    float h2 = hash21(float2(col * 2.11 + k * 7.0, sd + 19.0));
    float h3 = hash21(float2(col * 0.73 + k * 5.0, sd + 41.0));
    float v = v0 * (0.6 + 0.8 * h1);
    float gap = rows * (1.0 - density) * (0.3 + 2.2 * h2) + 2.0;
    float period = rows + trail + gap;
    float head = floor(frac((t * v) / period + h3) * period);   // baja de celda en celda
    float d = head - row;                                        // celdas detras de la cabeza
    if (d < 0.0 || d >= trail)
        return float2(0.0, 0.0);
    float b = 1.0 - d / trail;
    float ph = saturate(1.0 - d / max(head_length, 1.0));
    return float2(lerp(b, b * b, 0.5), ph * ph);
}

// ---- Caracteres -------------------------------------------------------------------------------

// Bit (x, y) del caracter con filas r0..r2; 0 fuera de la rejilla de gw x 12
float glyphBit(float4 r0, float4 r1, float4 r2, float gw, float x, float y)
{
    if (x < 0.0 || x > gw - 1.0 || y < 0.0 || y > 11.0)
        return 0.0;
    float4 r4 = y < 3.5 ? r0 : (y < 7.5 ? r1 : r2);
    float k = y - 4.0 * floor(y / 4.0);
    float row = k < 0.5 ? r4.x : (k < 1.5 ? r4.y : (k < 2.5 ? r4.z : r4.w));
    return fmod(floor(row / exp2(x) + 0.001), 2.0);
}

// Caracter gi del mapa de bits en q (0..1 dentro de la celda), con los bits interpolados para que
// el borde salga suave. box = (x, y, ancho, alto) de la rejilla dentro de la celda, gw = bits a lo
// ancho, aa = suavizado del borde en unidades de bit. Devuelve (trazo, resplandor).
float2 bitmapGlyph(float2 q, float gi, bool film, bool flip, float4 box, float gw, float aa)
{
    float qx = flip ? 1.0 - q.x : q.x;
    float2 u = float2((qx - box.x) / box.z * gw, (q.y - box.y) / box.w * 12.0) - 0.5;
    float2 i = floor(u);
    float2 f = u - i;
    float4 r0;
    float4 r1;
    float4 r2;
    if (film)
        filmRows(gi, r0, r1, r2);
    else
        glyphRows(gi, r0, r1, r2);
    float a = glyphBit(r0, r1, r2, gw, i.x, i.y);
    float b = glyphBit(r0, r1, r2, gw, i.x + 1.0, i.y);
    float c = glyphBit(r0, r1, r2, gw, i.x, i.y + 1.0);
    float d = glyphBit(r0, r1, r2, gw, i.x + 1.0, i.y + 1.0);
    float v = lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
    float thr = clamp(0.5 - (stroke - 0.12) * 1.5, 0.2, 0.8);    // Grosor mueve el umbral
    float mask = smoothstep(thr - aa, thr + aa, v);
    float halo = smoothstep(0.0, thr + aa, v);
    return float2(mask, halo);
}

float segDist(float2 p, float2 a, float2 b)
{
    float2 pa = p - a;
    float2 ba = b - a;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return length(pa - ba * h);
}

// Punto (i, j) de la rejilla de 3x4 dentro de la celda, en px
float2 node(float i, float j, float2 cell)
{
    return float2(0.2 + 0.3 * i, 0.12 + 0.253 * j) * cell;
}

// Distancia en px de p (dentro de la celda) al caracter gid. 23 trazos posibles: 8 rayas, 9 palos y
// 6 diagonales; cada uno se dibuja o no segun el hash, y uno siempre va para que nunca salga vacio.
float strokeDist(float2 p, float2 cell, float gid)
{
    float forced = floor(hash21(float2(gid, 91.0)) * 23.0);
    float dmin = 1e6;
    for (int k = 0; k < 23; k++) {
        float fk = float(k);
        float r = hash21(float2(gid, fk * 7.13 + 1.0));
        float2 a;
        float2 b;
        float prob;
        if (k < 8) {
            float i = fmod(fk, 2.0);
            float j = floor(fk / 2.0);
            a = node(i, j, cell);
            b = node(i + 1.0, j, cell);
            prob = 0.36;
        } else if (k < 17) {
            float m = fk - 8.0;
            float i = fmod(m, 3.0);
            float j = floor(m / 3.0);
            a = node(i, j, cell);
            b = node(i, j + 1.0, cell);
            prob = 0.36;
        } else {
            float m = fk - 17.0;
            float i = fmod(m, 2.0);
            float j = floor(m / 2.0);
            // "/" o "\" segun otro hash
            float flip = step(0.5, hash21(float2(gid, fk * 3.31 + 5.0)));
            a = node(i + 1.0 - flip, j, cell);
            b = node(i + flip, j + 1.0, cell);
            prob = 0.2;
        }
        if (r < prob || fk == forced)
            dmin = min(dmin, segDist(p, a, b));
    }
    return dmin;
}

// (trazo, resplandor) del caracter gid en la celda; blur = desenfoque de la capa (0..1)
float2 glyph(float2 pc, float2 cell, float gid, float blur)
{
    float2 g;
    if (charset == 3) {
        float dist = strokeDist(pc, cell, gid);
        float hw = max(stroke * cell.x * 0.5, 0.6);
        float soft = 0.5 + blur * cell.x * 0.12;
        g = float2(1.0 - smoothstep(hw - soft, hw + soft, dist),
                   exp(-max(dist - hw, 0.0) / (cell.x * 0.12)));
    } else if (charset == 4) {
        // Glifos de la pelicula: ya vienen en espejo; rejilla cuadrada centrada en la celda, asi
        // queda aire entre un caracter y el de abajo
        float gi = floor(hash21(float2(gid, 17.0)) * 55.0);
        float side = 0.92 * cell.x / cell.y;
        float bitPx = cell.x * 0.92 / 12.0;                      // px por bit
        float aa = min(0.5 / max(bitPx, 0.5) + blur * 0.35, 0.5);
        g = bitmapGlyph(pc / cell, gi, true, false, float4(0.04, 0.5 - side * 0.5, 0.92, side), 12.0, aa);
    } else {
        float h = hash21(float2(gid, 17.0));
        float gi = charset == 2 ? 46.0 + floor(h * 10.0) : floor(h * (charset == 1 ? 46.0 : 56.0));
        bool flip = mirror && gi < 46.0 && hash21(float2(gid, 29.0)) < 0.6;
        float bitPx = cell.x * 0.8 / 8.0;                        // px por bit
        float aa = min(0.5 / max(bitPx, 0.5) + blur * 0.35, 0.5);
        g = bitmapGlyph(pc / cell, gi, false, flip, float4(0.1, 0.06, 0.8, 0.88), 8.0, aa);
    }
    return g;
}

// ---- Estilos de la pelicula -------------------------------------------------------------------
// Siguen el analisis de Rezmason/matrix (MIT): versions.operator (1999) y versions.classic (2003).
//   - Los caracteres no se mueven. En cada columna corre una onda de diente de sierra deformada
//     con wobble: brillo = 1 - frac(wobble((fila * 0.01 + tiempo de la columna) / largo)).
//   - base = brillo * 1.1 - 0.5; solo se ve lo que queda arriba de 0. La cabeza (cursor) es la
//     celda mas brillante que la de abajo y va con su propio color.
//   - En 1999 todos los caracteres visibles que no son cabeza valen 0.22 (sin degradado).
//   - El valor (base x cobertura del glifo) recibe el bloom y despues pasa por la paleta.
// Aqui el bloom se calcula sin pasadas extra: las escalas chicas salen del borde suave del propio
// glifo y las grandes de sumar las celdas vecinas con gaussianas (cobertura media de un glifo).

float wobble(float x)
{
    return x + 0.3 * sin(1.41421356 * x) + 0.2 * sin(2.23606798 * x);
}

// Brillo del diente de sierra en la celda (col, fila contada desde abajo)
float filmBright(float col, float rowUp, float simT, float fall, float len, float sd)
{
    float colOffset = hash21(float2(col, sd + 101.0)) * 1000.0;
    float colSpeed = hash21(float2(col + 0.1, sd + 103.0)) * 0.5 + 0.5;
    float colTime = colOffset + simT * fall * colSpeed;
    return 1.0 - frac(wobble(((rowUp + 0.5) * 0.01 + colTime) / len));
}

// Onda en caja de 1999: un cuadro que se abre desde un punto al azar, mas o menos cada 10 s.
// sp = posicion en la rejilla (0..1 a lo ancho), g = alto / ancho de la celda.
float boxRipple(float2 sp, float simT, float g)
{
    float rt = (simT * 0.5 + sin(simT) * 0.2) * 0.2 + 1.0;
    float n = floor(rt);
    float2 offset = float2(frac(sin(n * 591.32) * 43758.5453), frac(cos(n * 391.32) * 43758.5453)) - 0.5;
    float2 rp = sp * 2.0 - 1.0 + offset;
    float2 bd = abs(rp) * float2(1.0, g);
    float v = frac(rt) * 30.0 - max(bd.x, bd.y);
    return (v > 0.0 && v < 0.2) ? 0.75 : 0.0;
}

// (valor normal, valor de cabeza) de la celda, como en la pasada de lluvia de Rezmason
float2 filmCell(float col, float rowUp, float simT, float fall, float len, float g, float N, float sd)
{
    float b = filmBright(col, rowUp, simT, fall, len, sd);
    float below = filmBright(col, rowUp - 1.0, simT, fall, len, sd);
    bool cursor = b > below;
    float base = b * 1.1 - 0.5;
    if (style == 0 && base > 0.0 && !cursor)
        base = 0.22;
    if (style == 0 && film_ripples)
        base += boxRipple((float2(col, rowUp) + 0.5) / N, simT, g);
    base = max(base, 0.0);
    return cursor ? float2(0.0, base) : float2(base, 0.0);
}

// Paletas: 1999 = hsl(0.4, 0.8, 0 / 0.5 / 1); 2003 = hsl(0.3, 0.9, l) en l = 0, 0.2, 0.7, 0.8
float3 filmPalette(float x)
{
    x = saturate(x);
    if (style == 0) {
        float3 mid = float3(0.1, 0.9, 0.42);
        return x < 0.5 ? mid * (x / 0.5) : lerp(mid, float3(1.0, 1.0, 1.0), (x - 0.5) / 0.5);
    }
    float3 c1 = float3(0.092, 0.38, 0.02);
    float3 c2 = float3(0.538, 0.97, 0.43);
    float3 c3 = float3(0.692, 0.98, 0.62);
    if (x < 0.2)
        return c1 * (x / 0.2);
    if (x < 0.7)
        return lerp(c1, c2, (x - 0.2) / 0.5);
    return lerp(c2, c3, saturate((x - 0.7) / 0.1));
}

float4 filmRain(float2 p, float2 S, float t, float4 src)
{
    bool y99 = style == 0;
    float N = (y99 ? 108.0 : 80.0) / film_scale;                 // columnas a lo ancho
    float g = y99 ? 1.35 : 1.0;                                  // alto / ancho de la celda
    float len = y99 ? 1.5 : 0.75;
    float fall = y99 ? 0.6 : 0.3;
    float crop = y99 ? 0.15 : 0.0;
    float strength = (y99 ? 0.75 : 0.7) * film_bloom;
    float bsize = y99 ? 0.6 : 0.4;
    float thr = y99 ? 0.0 : 0.1;
    float3 cursorRGB = y99 ? float3(0.32, 1.0, 0.49) : float3(0.756, 1.0, 0.46);
    float cursorK = y99 ? 3.0 : 2.0;
    float sd = seed;
    float simT = t * film_speed;

    // Rejilla: N columnas en el lado largo, celdas de alto g; filas contadas desde abajo
    float cw = max(S.x, S.y) / N;
    float chh = cw * g;
    float col = floor(p.x / cw);
    float yUp = (S.y - p.y) / chh;
    float rowUp = floor(yUp);
    float2 l = float2(p.x / cw - col, 1.0 - (yUp - rowUp));     // dentro de la celda, y hacia abajo

    float2 own = filmCell(col, rowUp, simT, fall, len, g, N, sd);

    // Glifo: cambia al azar (2003: cada ~0.56 s; 1999: cada ~1.7 s, a saltos de 8 cuadros)
    float rate = y99 ? 0.6 : 1.8;
    float tq = y99 ? floor(simT * 7.5) / 7.5 : simT;
    float age0 = hash21(float2(col + 0.5, rowUp + sd));
    float gi = floor(hash21(float2(col * 1.7 + floor(tq * rate + age0) * 3.1, rowUp + sd * 7.0)) * 55.0);
    float2 c = 0.5 + (1.0 - crop) * (l - 0.5);                   // el recorte amplia el glifo
    float bitPx = cw / (1.0 - crop) / 12.0;
    float aa = min(0.5 / max(bitPx, 0.5), 0.5);
    float2 gm = bitmapGlyph(c, gi, true, false, float4(0.0, 0.0, 1.0, 1.0), 12.0, aa);
    float cov = gm.x;

    // Bloom. Escala i: sigma = 0.75 * 2^i / tamano en px de render (= celdas * N / 1440).
    float avgCov = y99 ? 0.4 : 0.32;
    float2 bloom = float2(own.x, own.y) * gm.y * (0.96549 + 0.92832);     // escalas 0 y 1
    float s2 = 3.0 / bsize * N / 1440.0;
    float s3 = s2 * 2.0;
    float s4 = s2 * 4.0;
    float2 lc = float2(l.x - 0.5, (0.5 - l.y) * g);              // pixel respecto al centro, en anchos
    for (int dx = -3; dx <= 3; dx++) {
        for (int dy = -2; dy <= 2; dy++) {
            float2 v = filmCell(col + float(dx), rowUp + float(dy), simT, fall, len, g, N, sd);
            v = float2(v.x >= thr ? v.x : 0.0, v.y >= thr ? v.y : 0.0) * avgCov;
            if (v.x + v.y > 0.0) {
                float2 d = lc - float2(float(dx), float(dy) * g);
                float d2 = dot(d, d);
                float w = 0.88790 * exp(-d2 / (2.0 * s2 * s2)) / (s2 * s2)
                        + 0.84343 * exp(-d2 / (2.0 * s3 * s3)) / (s3 * s3)
                        + 0.79370 * exp(-d2 / (2.0 * s4 * s4)) / (s4 * s4);
                bloom += v * w * g / 6.2831853;
            }
        }
    }
    bloom *= strength;

    float dith = hash21(p + frac(t) * 61.0) * 0.05 / 3.0;
    float3 rgb = filmPalette(own.x * cov + bloom.x - dith)
               + min(cursorRGB * cursorK * (own.y * cov + bloom.y), 1.0);

    if (mode == 0)
        return float4(rgb, saturate(max(rgb.r, max(rgb.g, rgb.b))));

    // Revela: la luz de la lluvia hace de ventana a la imagen; base_level deja ver todos los glifos
    float3 tinted = lerp(src.rgb, rain_color.rgb * luma(src.rgb) / max(luma(rain_color.rgb), 0.05), tint);
    float win = max(saturate(max(rgb.r, max(rgb.g, rgb.b)) * 1.4), base_level * cov);
    float3 outc = (tinted * win + cursorRGB * min(own.y * cov, 1.0) * 0.6) * src.a;
    return float4(outc, saturate(win + own.y * cov) * src.a);
}

// ---- Capa -------------------------------------------------------------------------------------

// Capa L (0 = la de enfrente): devuelve la lluvia premultiplicada (rgb, a)
// Capa con tamaño, brillo y desenfoque explícitos; L solo separa la semilla y el desfase de la rejilla
float4 rainLayerP(float2 p, float2 S, float L, float sz, float lum, float blur, float t, float4 src)
{
    float sd = seed + L * 17.0;

    // Celdas un poco mas altas que anchas; cada capa corrida para que no se alineen
    float ch = max(char_size * 0.01 * S.y * sz, 5.0);
    float2 cell = float2(ch * (charset == 4 ? 0.85 : 0.7), ch);  // los de la pelicula son cuadrados
    float2 pl = p + L * float2(0.37, 0.61) * cell;
    float col = floor(pl.x / cell.x);
    float row = floor(pl.y / cell.y);
    float rows = ceil(S.y / cell.y) + 1.0;

    float v0 = speed * lerp(1.0, sz, 0.7);                       // atras caen mas despacio
    float b = 0.0;
    float ph = 0.0;
    for (int k = 0; k < 8; k++) {
        if (k < drops) {
            float2 g = drop(col, row, float(k), rows, t, v0, sd);
            b = max(b, g.x);
            ph = max(ph, g.y);
        }
    }
    if (b <= 0.0 && (mode == 0 || base_level <= 0.0))
        return float4(0.0, 0.0, 0.0, 0.0);

    // Caracter de la celda: cambia solo cada tanto; en la cabeza, hasta 8 veces mas rapido
    float hc = hash21(float2(col, row + sd * 13.0));
    float rate = change_rate * (0.3 + 1.4 * hc) * (1.0 + 7.0 * ph);
    float gid = floor(hc * 997.0) + floor(t * rate + hc * 10.0) * 1.618;
    float2 gm = glyph(pl - float2(col, row) * cell, cell, gid, blur);
    float mask = gm.x;
    float halo = gm.y * glow;

    float3 rgb;
    float a;
    if (mode == 0) {
        float3 c = lerp(rain_color.rgb, head_color.rgb, ph);
        float inten = (mask + halo * 0.45) * b * (1.0 + 0.4 * ph) * lum;
        rgb = c * inten;
        a = saturate(inten);
    } else {
        // La estela es una ventana a la imagen: en los caracteres (Revela = 0) o en toda la celda
        // (Revela = 1). La cabeza se enciende con su color, como en la lluvia clasica.
        float3 tinted = lerp(src.rgb, rain_color.rgb * luma(src.rgb) / max(luma(rain_color.rgb), 0.05), tint);
        // Todas las celdas muestran su caracter con el brillo de la imagen (al menos base_level), asi
        // la imagen completa queda armada con caracteres; la lluvia la enciende al pasar y, con
        // Revela, llena tambien el hueco entre los trazos.
        float bb = max(b, base_level);
        float win = (mask * bb + (1.0 - mask) * reveal * b) * lum;
        float hl = (mask * 0.85 + halo * 0.3) * ph * lum;
        float3 gl = tinted * halo * 0.35 * bb * (1.0 - ph) * lum; // resplandor del color de la imagen
        rgb = (tinted * win * (1.0 - hl) + head_color.rgb * hl + gl) * src.a;
        a = saturate(win + hl + luma(gl)) * src.a;
    }
    return float4(rgb, a);
}

// ---------------------------------------------------------------------------------------------

// Capa L de las fijas (0 = delantera), como en la lluvia digital original
float4 rainLayer(float2 p, float2 S, float L, float t, float4 src)
{
    float sz = L < 0.5 ? 1.0 : (L < 1.5 ? 0.62 : 0.42);
    float lum = L < 0.5 ? 1.0 : (L < 1.5 ? 0.5 : 0.28);
    float blur = L < 0.5 ? 0.0 : (L < 1.5 ? 0.5 : 1.0);
    return rainLayerP(p, S, L, sz, lum, blur, t, src);
}

// ---- Profundidad ------------------------------------------------------------------------------

// Cuanto se ve un elemento a profundidad z sobre una escena a profundidad d (§7 del contrato:
// delante si z + depth_edge_bias >= d), con un borde suave de ancho depth_soft
float depthVis(float z, float d)
{
    float k = max(depth_soft, 1e-4);
    return smoothstep(-k, k, z + depth_edge_bias - d);
}

// Profundidad de la capa L (0 = delantera) cuando hay n capas
float layerDepth(float L, float n)
{
    return n > 1.5 ? lerp(rain_near, rain_far, L / (n - 1.0)) : rain_near;
}

// Peso de la banda k (de n, centros en (k + 0.5) / n) para una escena a profundidad d.
// Los pesos de bandas vecinas suman 1; band_sharp acorta la mezcla hacia un corte.
float bandWeight(float k, float n, float d)
{
    float dd = clamp(d, 0.5 / n, 1.0 - 0.5 / n);
    float x = abs(dd - (k + 0.5) / n) * n;                       // 0 en su centro, 1 en el vecino
    return saturate(0.5 + (0.5 - x) / max(1.0 - band_sharp, 0.05));
}

// La lluvia que sigue a la escena: cada banda con el tamaño, brillo y desenfoque de su profundidad
float4 bandRain(float2 p, float2 S, float t, float4 src, float d)
{
    float n = float(clamp(band_count, 2, 5));
    float4 rain = float4(0.0, 0.0, 0.0, 0.0);
    for (int i = 0; i < 5; i++) {
        float k = float(i);
        if (k < n) {
            float w = bandWeight(k, n, d);
            if (w > 0.0) {
                float z = (k + 0.5) / n;                         // 0 = lejos, 1 = cerca
                float sz = lerp(band_far_size, 1.0, z);
                float lum = lerp(band_far_light, 1.0, z);
                float blur = lerp(band_far_blur, 0.0, z);
                rain += rainLayerP(p, S, n - 1.0 - k, sz, lum, blur, t, src) * w;
            }
        }
    }
    return rain;
}

float4 mainImage(VertData v_in) : TARGET
{
    float2 uv = v_in.uv;
    float2 S = uv_size;
    float t = elapsed_time;
    float4 src = image.Sample(textureSampler, uv);
    // El mapa se lee con el uv de la fuente: este filtro no expande bordes (§6)
    float d = depth_on ? depth_sample(uv) : 0.0;

    // De atras hacia adelante: cada capa encima de la anterior, tapada por lo que este delante
    float4 rain = float4(0.0, 0.0, 0.0, 0.0);
    float zFront = film_depth;
    if (style < 2) {
        rain = filmRain(uv * S, S, t, src);
        if (depth_on)
            rain *= depthVis(film_depth, d);
    } else if (depth_on && depth_mode == 1) {
        rain = bandRain(uv * S, S, t, src, d);
        zFront = 2.0;                                            // nada queda delante de la lluvia
    } else {
        float n = float(clamp(layers, 1, 3));
        zFront = layerDepth(0.0, n);
        for (int i = 2; i >= 0; i--) {
            if (i < layers) {
                float4 l = rainLayer(uv * S, S, float(i), t, src);
                if (depth_on)
                    l *= depthVis(layerDepth(float(i), n), d);
                rain = l + rain * (1.0 - l.a);
            }
        }
    }

    // Lo que esta delante de la capa delantera sale de la lluvia con su brillo normal
    float fg = depth_on ? (1.0 - depthVis(zFront, d)) * subject_light : 0.0;
    float bgLevel = lerp(background, 1.0, fg);

    // Fondo: la imagen atenuada sobre negro opaco, o desvanecida hacia transparente
    float3 bgRGB = transparent_bg ? src.rgb : src.rgb * src.a * bgLevel;
    float bgA = transparent_bg ? src.a * bgLevel : 1.0;

    // La lluvia encima del fondo
    float oa = rain.a + bgA * (1.0 - rain.a);
    return float4((rain.rgb + bgRGB * bgA * (1.0 - rain.a)) / max(oa, 1e-4), oa);
}
