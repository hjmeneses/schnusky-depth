# Depth Contract v1

> SchnuskySoft — contrato común para consumir mapas de profundidad en shaders de OBS.
> Estado: **v1 publicado** · Versión: `1` · Productor de referencia: [Schnusky Depth Engine](https://github.com/hjmeneses/schnusky-depth-engine)
> Revisión 2026-12-10: verificaciones V1–V4 hechas en OBS 33 (§9); cambian el muestreo (§4, §6) y los uniforms (§5).
> Revisión 2026-12-28: transporte de video, con el mapa en el mismo archivo (§8). Compatible: los shaders no cambian.

## 1. Propósito

Definir **cómo se entrega y cómo se interpreta** un mapa de profundidad, sin importar quién lo generó:

- **Hito 1:** mapa externo, colocado a mano.
- **Hito 2:** mapa generado por Schnusky Depth Engine (Depth Anything V2 Small + ONNX Runtime).

Regla de oro: **un shader que cumple este contrato no se modifica cuando cambia el productor del mapa.**

## 2. Alcance

| Incluido | Fuera de alcance (v1) |
|---|---|
| Imágenes estáticas y video en archivo (§8) | Fuentes en vivo |
| Profundidad relativa | Profundidad métrica (metros) |
| Un mapa por imagen | Múltiples capas / normales / segmentación |
| Transporte por archivo | Texturas compartidas entre plugins |

## 3. Semántica

| Propiedad | Valor |
|---|---|
| Tipo | Profundidad **relativa** (orden, no distancia real) |
| Rango | `0.0 .. 1.0`, normalizado por imagen |
| Convención | **`1.0` = cerca**, **`0.0` = lejos** |
| Resolución | Libre |
| Relación de aspecto | La misma que la imagen fuente (tolerancia ±0.5 %). **El productor reescala** para cumplirla: la salida de Depth Anything usa lados múltiplos de 14 y por sí sola no cumple (4032×3024 → 518×392 es −0.9 %) |
| Alineación | El píxel `(u, v)` del mapa corresponde al `(u, v)` de la fuente. Sin recortes ni padding |

La convención coincide con la salida de Depth Anything (disparidad inversa): no hay que invertir en el caso normal.

## 4. Codificación

PNG **RGBA 8 bits por canal**, con 16 bits de profundidad empaquetados:

| Canal | Contenido |
|---|---|
| R | Byte alto de la profundidad |
| G | Byte bajo de la profundidad |
| B | `0` (reservado) |
| A | `255` siempre |

```
d16 = round(depth * 65535)
R   = d16 >> 8
G   = d16 & 0xFF
```

Decodificación en shader (valores muestreados en `0..1`):

```
depth = (R * 65280.0 + G * 255.0) / 65535.0
```

**Reglas:**

- **A debe ser 255.** obs-shaderfilter carga la imagen con `GS_IMAGE_ALPHA_PREMULTIPLY_SRGB`: R, G y B pasan a lineal, se multiplican por A y vuelven a sRGB. Con A = 255 los bytes no cambian (comprobado con los 256 valores); con A = 128 se corrompe casi todo el mapa (§9).
- **Sin perfil de color ni gamma** (sin chunks `iCCP`, `gAMA` ni `sRGB`). OBS los ignora (un mapa con `gAMA` + `sRGB` llega intacto, §9), pero otras herramientas no: los valores son datos, no color.
- **Muestreo lineal permitido.** Como `d = 256·R + G` es lineal, interpolar R y G por separado es lo mismo que interpolar `d`: el filtro `Linear` del hardware da el bilineal de la profundidad. El error medido contra un bilineal exacto es < 1·10⁻⁴ en mapas suaves y < 1·10⁻² en el peor caso (ruido de rango completo); viene de los 8 bits de precisión de los pesos del filtro. Para leer el valor exacto de un texel se usa `Load` o `Filter = Point`.
- **La precisión entre texels depende del driver.** Mesa llvmpipe (el render por software de Linux, que también usan máquinas virtuales, WSL y escritorios remotos sin GPU) redondea a 8 bits por canal el resultado del filtro. Entre dos texels, R pierde su parte fraccionaria y el error en `d` llega hasta ±0.5·256/65535 ≈ 0.002. Es decir, entre texels la profundidad queda en unos 8 bits efectivos, y en un mapa suave el 55 % de los píxeles supera 1·10⁻³ (§9, V6). En los centros de texel sigue siendo exacta. En NVIDIA (D3D11 y OpenGL) no pasa. **Solución en el contrato:** si se llena el uniform opcional `depth_size`, la referencia hace el bilineal a mano con `Load` sobre `d` ya decodificado. Así da el valor exacto en cualquier driver: 0 / 65 536 errores en NVIDIA y en llvmpipe (§9). Sin `depth_size` se usa el filtro del hardware.
- **Un solo `sampler_state` por textura.** En OpenGL, OBS asocia un único sampler a cada textura: si un shader muestrea `depth_map` con dos `sampler_state` distintos, solo uno se aplica y el otro se ignora sin aviso (en D3D11 sí funcionan los dos). Comprobado en §9.
- **Sin mipmaps:** OBS crea las texturas de imagen con un solo nivel.

**Por qué no un PNG de 16 bits nativo:** el cargador de OBS los reduce a RGBA de 8 bits (`graphics-ffmpeg.c`, `gs_float4_to_u8x4`; medido en §9: error de hasta 1/510). El empaquetado en RG sobrevive a cualquier pipeline de 8 bits.

## 5. Uniforms

Todo shader consumidor expone exactamente estos nombres:

| Uniform | Tipo | Default | Significado |
|---|---|---|---|
| `depth_map` | `texture2d` con `widget_type = "file"` | — | Mapa codificado según §4 |
| `depth_invert` | `bool` | `false` | Si es `true`: `d = 1 - d` (mapas con convención opuesta) |
| `depth_gamma` | `float` (mínimo 0.01) | `1.0` | Curva: `d = pow(d, depth_gamma)`, aplicada después de `invert` |
| `depth_edge_bias` | `float` | `0.0` | Margen de oclusión para tolerar halos en contornos (§7) |
| `depth_size` | `float2` (opcional) | `{0, 0}` | Tamaño exacto del mapa en píxeles, el mismo `depth_size` del JSON (§8). Con 0 se usa el filtro del hardware; con el valor puesto, el bilineal manual de precisión completa (§4) |

Y define, sin exponerlo en la interfaz:

```hlsl
#define DEPTH_CONTRACT_VERSION 1
```

Orden de procesamiento: **muestrear (lineal) → decodificar → invertir → gamma**. Con `depth_size`: **leer 4 texels → decodificar → interpolar → invertir → gamma**.

Notas:

- **`widget_type = "file"` es obligatorio.** Sin esa anotación, obs-shaderfilter muestra una lista de fuentes en lugar de un selector de archivo. Si alguien elige ahí una fuente de imagen, el mapa llega por otro camino (un texrender con espacio de color) que este contrato no cubre.
- **`depth_size` es opcional, no obligatorio.** OBS no ofrece `GetDimensions` en OpenGL, así que el tamaño tiene que escribirlo alguien: el usuario a mano en el Hito 1, y más adelante el plugin productor. Con 0 todo funciona con el filtro del hardware, exacto en GPUs reales. **Un valor equivocado desalinea el mapa:** debe ser exactamente el tamaño del PNG.
- **`DEPTH_CONTRACT_VERSION` es un `#define`, no un uniform**, para que no aparezca como un número editable en las propiedades del filtro.
- **`depth_gamma` se limita a 0.01 como mínimo:** `pow(0, 0)` puede dar NaN.

## 6. Referencia de muestreo (obs-shaderfilter)

```hlsl
#define DEPTH_CONTRACT_VERSION 1

uniform texture2d depth_map<string label = "Mapa de profundidad"; string widget_type = "file";>;
uniform bool  depth_invert = false;
uniform float depth_gamma<string widget_type = "slider"; float minimum = 0.01; float maximum = 4.0; float step = 0.01;> = 1.0;
uniform float depth_edge_bias<string widget_type = "slider"; float minimum = -0.2; float maximum = 0.2; float step = 0.001;> = 0.0;
// Opcional (§5): tamaño exacto del mapa en píxeles, tal como viene en el JSON. 0 = filtro del hardware.
uniform float2 depth_size<string label = "Tamaño del mapa en px (opcional, 0 = automático)";> = {0.0, 0.0};

// El único sampler de depth_map (§4: uno por textura). Load no usa sampler.
sampler_state depth_linear {
    Filter   = Linear;
    AddressU = Clamp;
    AddressV = Clamp;
};

float depth_decode(float2 rg)
{
    return (rg.r * 65280.0 + rg.g * 255.0) / 65535.0;
}

// Un texel exacto, con el mismo borde que AddressU/V = Clamp
float depth_texel(int2 p)
{
    p = clamp(p, int2(0, 0), int2(depth_size) - int2(1, 1));
    return depth_decode(depth_map.Load(int3(p, 0)).rg);
}

// Bilineal sobre d ya decodificado: precisión completa en cualquier driver (§4)
float depth_bilinear(float2 uv)
{
    float2 p = uv * depth_size - 0.5;
    float2 f = frac(p);
    int2 b = int2(floor(p));
    float d00 = depth_texel(b);
    float d10 = depth_texel(b + int2(1, 0));
    float d01 = depth_texel(b + int2(0, 1));
    float d11 = depth_texel(b + int2(1, 1));
    return lerp(lerp(d00, d10, f.x), lerp(d01, d11, f.x), f.y);
}

// Profundidad decodificada, sin invertir ni gamma
float depth_raw(float2 uv)
{
    if (depth_size.x >= 1.0 && depth_size.y >= 1.0)
        return depth_bilinear(uv);
    // SampleLevel y no Sample: se puede llamar dentro de bucles por capa
    return depth_decode(depth_map.SampleLevel(depth_linear, uv, 0.0).rg);
}

// uv de la fuente (§6): con expansión de bordes en el filtro, convertir antes de llamar
float depth_sample(float2 uv)
{
    float d = depth_raw(uv);
    if (depth_invert)
        d = 1.0 - d;
    return pow(saturate(d), max(depth_gamma, 0.01));
}
```

Este bloque es la **implementación de referencia** y se distribuye como `include/depth_contract.effect`. Un shader lo usa con:

```hlsl
#include "include/depth_contract.effect"
```

El `#include` lo resuelve obs-shaderfilter, no el compilador de efectos de libobs (V5, §9). Por eso tiene reglas propias:

- **Solo funciona con "Cargar shader desde archivo".** Si el shader se pega como texto, la línea llega tal cual al compilador y no se expande. En ese caso el bloque se pega completo.
- **La línea va en la columna 0,** exactamente `#include "ruta"`: comillas dobles, sin espacios antes y sin `<...>`.
- **La ruta es relativa a la carpeta del shader.** `../` funciona: los shaders de `shaders/` usan `#include "../include/depth_contract.effect"`.
- **La ruta del shader guardada en los ajustes (`shader_file_name`) debe usar `/`.** Si usa `\` y el shader tiene un `#include`, OBS se cae al cargarlo. El selector de archivos de OBS ya guarda `/`. El riesgo está en herramientas que escriban el ajuste (websocket, scripts o la colección editada a mano): el productor nunca debe escribir rutas con `\`.
- **Un solo nivel de include.** En Windows, obs-shaderfilter arma la ruta absoluta del archivo incluido con `\`. Por eso cualquier `#include` dentro de un archivo incluido tira OBS, aunque todas las rutas usen `/`. Verificado en OBS 33.0.3 con una cadena a → n1 → b. `depth_contract.effect` no incluye nada, y los shaders consumidores no deben ofrecerse como include de otros.
- `#include <...>` también tira OBS (acceso nulo en `dstr_ncat`).
- Incluir el bloque dos veces no da error: libobs solo emite las funciones que se usan. Aun así, se incluye una sola vez.
- Para detectar el include faltante, el shader puede usar `#ifndef DEPTH_CONTRACT_VERSION`.
- obs-shaderfilter no vigila los archivos, ni el shader ni sus includes. Después de editar `depth_contract.effect`, usar el botón de recargar el efecto en cada filtro.

**Alineación con expansión de bordes:** si el filtro expande los bordes, el `uv` de salida ya no coincide con el `uv` de la fuente. El mapa se muestrea con el `uv` de la fuente; un shader que no haga esa conversión debe documentar que no admite expansión.

## 7. Oclusión

Un elemento del shader (glifo, partícula, texto) con profundidad `z` se dibuja **delante** de la escena en `uv` si:

```
z + depth_edge_bias >= depth_sample(uv)
```

- `depth_edge_bias > 0` → el elemento "gana" cerca de los bordes y reduce los huecos por halos.
- `depth_edge_bias < 0` → la escena "gana" y los contornos quedan más limpios, pero con posibles cortes.

Una transición suave (por ejemplo, con `smoothstep`) queda a criterio de cada shader. El contrato solo fija la comparación base.

## 8. Transporte y caché

### Hito 1 (manual)

Archivo junto a la imagen, con sufijo fijo. Lo genera `tools/encode_depth.py` a partir de un mapa en escala de grises de cualquier herramienta: reescala al aspecto de la foto (bilineal, porque el bicúbico fabrica halos en los bordes de profundidad), empaqueta en RG16 con A = 255 e imprime el `depth_size`. Con precisión completa: `tools/depth_local.py` corre Depth Anything V2 Small (ONNX, `onnx-community/depth-anything-v2-small`, Apache-2.0) en la máquina, con DirectML, y escribe el mapa y su `.depth.json` (§8). El demo web de Hugging Face no alcanza: su "16-bit raw output" es la disparidad cortada a enteros sin normalizar (unos 800 niveles en una foto de calle), y su "Grayscale depth map" tiene 256. El local dio 46 671 niveles distintos en la misma foto, con correlación 0.997 contra el demo:

```
foto.jpg
foto.depth.png
```

El shader recibe la ruta en el parámetro `depth_map` (selector de archivo, §5).

### Hito 2 (Depth Engine)

Caché persistente con clave determinista:

```
<cache_root>/schnusky-depth/v1/<key>.depth.png
<cache_root>/schnusky-depth/v1/<key>.json
```

La clave es el SHA-256 de este texto UTF-8, una línea por campo, en este orden:

```
schnusky-depth
<contract_version>
<source_sha256>
<model_id>
<model_sha256>
<input_size>
<refined_edges>
<depth_max_side>
```

Ejemplo:

```
schnusky-depth
1
3f1c…
depth-anything-v2-small
9a7e…
518
true
1024
```

Así, un cambio en el modelo, en sus pesos, en la resolución de entrada, en el refinado de bordes o en el tamaño del mapa guardado (`depth_max_side`, lado mayor en px) genera otra clave. Con la clave anterior (`sha256(bytes + model_id + version)`) esos cambios reutilizaban mapas viejos, y la concatenación sin separadores era ambigua.

Metadatos (`<key>.json`):

```json
{
  "contract_version": 1,
  "source_sha256": "…",
  "source_size": [4032, 3024],
  "depth_size": [1024, 768],
  "depth_max_side": 1024,
  "model_id": "depth-anything-v2-small",
  "model_sha256": "…",
  "model_license": "Apache-2.0",
  "input_size": 518,
  "encoding": "rg16-packed",
  "near": 1.0,
  "refined_edges": true,
  "created_utc": "2026-12-10T12:00:00Z",
  "producer": "schnusky-depth-engine 0.1.0"
}
```

`depth_size` ya está reescalado al aspecto de la fuente (§3). `input_size` es el lado menor que vio el modelo (un número). `producer` es opcional e informativo.

El sufijo `.depth.png` del Hito 1 sigue siendo válido en el Hito 2: si existe junto a la imagen, **tiene prioridad sobre la caché**. Así el mapa manual siempre puede ganar.

### Video (imagen y mapa en el mismo archivo)

Un video del doble de ancho, con la imagen a la izquierda y el mapa a la derecha; o del doble de alto, con el mapa abajo. Las dos mitades miden lo mismo. Lo escribe `tools/depth_video.py`; quien lo reproduce separa las mitades en dos texturas y entrega la segunda como `depth_map` (en OBS, [Schnusky FX](https://github.com/hjmeneses/schnusky-fx) desde la 0.6.0).

| Propiedad | Valor |
|---|---|
| Codificación | **Gris** (`R = G = B = d`), no RG16. Rango de video limitado, BT.709, croma neutro. 8 bits; 10 opcional |
| Convención | La de §3: blanco = cerca |
| Normalización | Una por toma, no por cuadro: nadie cambia de distancia porque otro se acercó |
| Sincronía | El cuadro *n* del mapa es el de la imagen *n*. Se emparejan por número, no por tiempo: los WebM redondean sus tiempos y el mapa se corría un cuadro |

**Los shaders no cambian:** con `R = G = d`, la fórmula de §4 da `(65280·d + 255·d) / 65535 = d`.

**Por qué no RG16:** el byte bajo salta de 255 a 0 en cada escalón y un códec con pérdida lo destruye. Medido con `samples/calle.jpg` a 1024×680, error medio de la profundidad: RG16 en H.264, 0.05 (percentil 99: 0.28); gris de 8 bits en H.264, 0.0012; gris de 10 bits en HEVC o VP9, 0.0005.

**En OBS 33** (Direct3D y OpenGL), un degradado en gris leído por el pack Optical Bokeh da lo mismo que el PNG del contrato: diferencia máxima 1/255, con video de 8 y de 10 bits. El motor copia el video a 8 bits por canal, así que hoy los 10 bits solo reducen el daño del códec.

## 9. Verificaciones

Las verificaciones se hicieron el 2026-12-10 con `tests/depthprobe`. Es un programa que arranca libobs y obs-shaderfilter reales, sin interfaz:

- dibuja una fuente de color con el filtro `tests/depth_test.shader`;
- lee el resultado de vuelta desde la GPU;
- cuenta los píxeles que superan cada umbral de error.

Cada píxel de salida es 0 o 1 por canal, así que ninguna conversión de color en la salida puede ocultar un error.

Entorno: OBS 33.1.0-beta1, NVIDIA GeForce GTX 1650 Ti, Windows, con Direct3D 11 y con OpenGL. En la tabla, "0 / 65 536" significa cero píxeles con error sobre un mapa de 256×256 que recorre todas las combinaciones de byte alto y bajo.

| ID | Qué se verificó | Resultado |
|---|---|---|
| V1 | ¿obs-shaderfilter carga PNG de 16 bits sin cuantizar? | **No.** Los reduce a 8 bits por canal. Error medido de hasta 1/510, en D3D11 y en OpenGL. Se confirma el empaquetado en R y G |
| V2 | ¿OBS convierte entre sRGB y lineal al cargar o al muestrear? | **Al muestrear, no:** usa `gs_effect_set_texture`, sin `_srgb`. **Al cargar, sí** (premultiplicación en sRGB), pero con A = 255 los bytes no cambian: 0 / 65 536. Los chunks `gAMA` y `sRGB` se ignoran: 0 / 65 536. Control: con A = 128 fallan 65 532 / 65 536 |
| V3 | ¿Se respetan `Load` y `Filter = Point` en D3D11 y OpenGL? | **Sí.** 0 / 65 536 en las dos APIs |
| V4 | ¿Cuánto cuesta muestrear en 16 capas? | **Despreciable.** A 1920×1080 la diferencia entre 1 lectura y 16 capas está dentro del ruido de la medición: alrededor de 0.05 ms, contando la lectura de vuelta. Bilineal manual y filtro lineal cuestan prácticamente lo mismo |
| — | ¿El filtro lineal del hardware da el bilineal correcto? | **Sí en NVIDIA,** si el shader usa un solo sampler (§4). Error menor que 1·10⁻⁴ en mapas suaves y menor que 1·10⁻² con ruido de rango completo. En un mapa lineal el error es 0. En Mesa llvmpipe es peor (V6) |
| — | Bilineal manual del include con `depth_size` | **Exacto en todos los drivers probados.** `tests/contract_test.shader` usa `include/depth_contract.effect`: con `depth_size` = 256×256, 0 / 65 536 errores contra el bilineal de referencia en ruido, mapa suave y mapa lineal, en D3D11, OpenGL de NVIDIA y Mesa llvmpipe. Con `-nosize` (filtro del hardware) da lo mismo que las filas de arriba. Costo en NVIDIA para 16 capas a 1080p: dentro del ruido |
| — | Usar dos `sampler_state` sobre la misma textura | **En OpenGL se aplica uno solo.** Con `depth_point` y `depth_linear` a la vez, el lineal se comportó como Point: falló el 81 % de los píxeles con error mayor que 1·10⁻³. Con solo `depth_linear` coincide con D3D11 |
| V5 | ¿obs-shaderfilter resuelve `#include` con ruta relativa? | **Sí, solo al cargar desde archivo.** obs-shaderfilter 2.6.1 expande el include como texto antes de compilar. `tests/v5/v5_include.shader` saca todo el contrato de `include/depth_contract.effect` y da los mismos resultados que el bloque pegado, en D3D11 y en OpenGL. Si la ruta del shader usa `\`, el proceso se cae (verificado, con un control sin include que funciona). Incluirlo dos veces compila. Reglas en §6 |
| V6 | Linux (Mesa) y macOS | **Linux con Mesa llvmpipe 26.0.8 (OBS 33.0.2, WSL): todo igual menos la precisión del filtro lineal.** Iguales a Windows: `Load` y Point exactos (0 / 65 536), alfa 254 sin cambios y alfa 128 corrupto, `gAMA` ignorado, PNG de 16 bits cuantizado, el include de V5, y la regla de un sampler por textura (con dos, el lineal vuelve a comportarse como Point). **Distinto:** el filtro lineal redondea su resultado a 8 bits por canal. Mapa suave: 35 880 / 65 536 con error > 1·10⁻³ (NVIDIA: 0 > 1·10⁻⁴). Ruido: 34 277 > 1·10⁻³ (NVIDIA: 2 416). Mapa lineal: 65 280 > 1·10⁻³ (NVIDIA: 0). Nada supera 1·10⁻² en ningún caso. Falta un GPU real en Linux (Intel/AMD con Mesa) y **macOS**, sin forma de probarlo aquí |

Para repetir las pruebas:

```powershell
python -I tests\make_maps.py tests\maps
cmake -S tests\depthprobe -B tests\depthprobe\build -DOBS_SRC=<obs-studio-33 con build_x64>
cmake --build tests\depthprobe\build --config Release
cd "C:\Program Files\obs-studio\bin\64bit"
<build>\Release\depthprobe.exe -d3d "C:/Program Files/obs-studio" <tests>/depth_test.shader <tests>/maps
<build>\Release\depthprobe.exe -gl  "C:/Program Files/obs-studio" <tests>/depth_test.shader <tests>/maps
```

Linux (distro `obs-test` de WSL): compilar con `gcc -O2 -o depthprobe main.c -I/usr/local/include/obs -L/usr/local/lib/x86_64-linux-gnu -lobs -lX11` y correr `tests/depthprobe/run_mesa.sh <dir del binario> <tests> <maps>`.

V5 usa el mismo comando con `<tests>/v5/v5_include.shader`.

Nota: `tests/depth_test.shader` usa a propósito dos samplers sobre la misma textura, para medir el efecto descrito arriba. En OpenGL, sus filas "Lineal HW vs manual" fallan por diseño. Para la comparación válida está `tests/depth_test_linear_only.shader`.

## 10. Licencias

- **Depth Anything V2 Small:** Apache-2.0. Compatible con distribución.
- **V2 Base / Large:** CC-BY-NC-4.0. **No** distribuir con el plugin sin revisar el uso comercial.
- El campo `model_license` del sidecar existe para que esto quede trazable por mapa.

## 11. Versionado

- Los cambios **compatibles** (uniforms nuevos con default, campos JSON nuevos) no cambian la versión.
- Los cambios **incompatibles** (convención, codificación, semántica de un uniform) suben a `v2` y van a un directorio de caché nuevo.
- Un shader que implementa `v1` debe funcionar sin cambios con cualquier productor `v1`.

## 12. Consumidores previstos

| Shader | Estado | Usa |
|---|---|---|
| Lluvia digital (Matrix) | **Hito 1 hecho:** `shaders/lluvia-profundidad.shader` | dos modos. **Oclusión** (§7): capas a profundidad fija que pasan entre los objetos. **Por bandas**: la escena se reparte en 2 a 5 bandas de profundidad y cada una lleva su propia lluvia, con tamaño, velocidad, brillo y desenfoque según su distancia |
| Bokeh | **Hecho:** [Schnusky FX](https://github.com/hjmeneses/schnusky-fx) 0.1.2, pack Optical Bokeh | CoC desde el mapa: `abs(d + depth_edge_bias - focal_distance) * falloff`; el mapa tiene prioridad sobre la máscara |
| Fog | Planeado | densidad por profundidad |
| Particles | Planeado | oclusión |
| Parallax | Planeado | desplazamiento UV |
| Texto | **Hecho:** `shaders/texto-profundidad.shader` | oclusión (§7) de otra fuente (un título de markdown-fx con sus efectos en vivo) puesta a una profundidad fija; ajuste del contorno con máximo/mínimo en un anillo |
