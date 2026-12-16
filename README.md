# Schnusky Depth

**SchnuskySoft — Independent Software Lab**

*English below.*

Un formato común para que los shaders de OBS usen **mapas de profundidad**: qué parte de una foto está cerca y qué parte está lejos. Quien hace el mapa y quien lo usa no necesitan conocerse: cualquier shader que siga el contrato funciona con cualquier productor.

![samples/calle.jpg, su mapa guardado como PNG del contrato (16 bits en R y G) y el mismo mapa decodificado: blanco = cerca](images/depth-contract.png)

- [`DEPTH_CONTRACT.md`](DEPTH_CONTRACT.md): el **Depth Contract v1**. Semántica (1 = cerca), codificación en PNG (16 bits empaquetados en R y G), parámetros de los shaders, oclusión, caché y lo medido en OBS 33 con Direct3D 11, OpenGL y Mesa.
- [`include/depth_contract.effect`](include/depth_contract.effect): el include de referencia para obs-shaderfilter, con los parámetros y `depth_sample()`.
- [`shaders/lluvia-profundidad.shader`](shaders/lluvia-profundidad.shader): lluvia digital con profundidad. En modo *oclusión* la lluvia pasa entre los objetos de la foto; en modo *por bandas* cada distancia tiene su propia lluvia.
- [`shaders/texto-profundidad.shader`](shaders/texto-profundidad.shader): pone otra fuente (por ejemplo un título de markdown-fx, con sus efectos en vivo) dentro de la foto a una profundidad fija: pasa por detrás de lo que está más cerca.
- [`tools/`](tools): `encode_depth.py` convierte un mapa en grises al formato del contrato; `depth_local.py` lo calcula con Depth Anything V2 Small en Python.
- [`tests/`](tests): shaders y programas de prueba (`depthprobe`, `framegrab`) que dibujan con la libobs real y leen la GPU de vuelta.

## Quién lo usa

| | |
|---|---|
| **Produce** | [Schnusky Depth Engine](https://github.com/hjmeneses/schnusky-depth-engine): filtro de OBS que calcula el mapa de cada foto y lo pasa a los efectos de la misma fuente |
| **Usa** | [Schnusky FX](https://github.com/hjmeneses/schnusky-fx) 0.1.2 (bokeh), `shaders/lluvia-profundidad.shader`, `shaders/texto-profundidad.shader` |

Para un shader propio: incluye `depth_contract.effect`, declara sus parámetros y lee `depth_sample(uv)`. Los detalles están en el §5 y el §6 del contrato.

## Licencia

MIT (`LICENSE`), para que cualquier shader o plugin pueda adoptar el contrato y copiar el include.

`lluvia-profundidad.shader` lleva dentro, como mapas de bits, los glifos de la película reconstruidos en [Rezmason/matrix](https://github.com/Rezmason/matrix) (MIT) y katakana y números de [Noto Sans JP](https://fonts.google.com/noto/specimen/Noto+Sans+JP) (OFL-1.1). El modelo que usa `depth_local.py`, [Depth Anything V2 Small](https://huggingface.co/onnx-community/depth-anything-v2-small), es Apache-2.0 y no va en este repo.

---

# English

A common format for OBS shaders to use **depth maps**: which part of a photo is near and which part is far. Whoever makes the map and whoever uses it don't need to know about each other: any shader that follows the contract works with any producer.

![samples/calle.jpg, its map stored as a contract PNG (16 bits in R and G) and the same map decoded: white = near](images/depth-contract.png)

- [`DEPTH_CONTRACT.md`](DEPTH_CONTRACT.md): the **Depth Contract v1** (in Spanish). Semantics (1 = near), PNG encoding (16 bits packed into R and G), shader parameters, occlusion, caching, and what was measured in OBS 33 with Direct3D 11, OpenGL and Mesa.
- [`include/depth_contract.effect`](include/depth_contract.effect): the reference include for obs-shaderfilter, with the parameters and `depth_sample()`.
- [`shaders/lluvia-profundidad.shader`](shaders/lluvia-profundidad.shader): digital rain with depth. In *occlusion* mode the rain passes between the objects in the photo; in *bands* mode each distance gets its own rain.
- [`shaders/texto-profundidad.shader`](shaders/texto-profundidad.shader): places another source (for example a markdown-fx title, with its effects live) inside the photo at a fixed depth: it passes behind whatever is nearer.
- [`tools/`](tools): `encode_depth.py` turns a grayscale map into the contract's format; `depth_local.py` computes one with Depth Anything V2 Small in Python.
- [`tests/`](tests): test shaders and programs (`depthprobe`, `framegrab`) that draw with the real libobs and read the GPU back.

## Who uses it

| | |
|---|---|
| **Produces** | [Schnusky Depth Engine](https://github.com/hjmeneses/schnusky-depth-engine): OBS filter that computes each photo's map and hands it to the effects on the same source |
| **Uses** | [Schnusky FX](https://github.com/hjmeneses/schnusky-fx) 0.1.2 (bokeh), `shaders/lluvia-profundidad.shader`, `shaders/texto-profundidad.shader` |

For your own shader: include `depth_contract.effect`, declare its parameters and read `depth_sample(uv)`. Sections 5 and 6 of the contract have the details.

## License

MIT (`LICENSE`), so any shader or plugin can adopt the contract and copy the include.

`lluvia-profundidad.shader` embeds, as bitmaps, the film glyphs reconstructed in [Rezmason/matrix](https://github.com/Rezmason/matrix) (MIT) and katakana and digits from [Noto Sans JP](https://fonts.google.com/noto/specimen/Noto+Sans+JP) (OFL-1.1). The model `depth_local.py` uses, [Depth Anything V2 Small](https://huggingface.co/onnx-community/depth-anything-v2-small), is Apache-2.0 and is not in this repo.
