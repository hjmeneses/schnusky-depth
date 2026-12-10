"""Escena sintética con profundidad conocida, para probar shaders del Depth Contract.

Escribe en <carpeta>:
  scene.png             foto 1280x720: pared lejana con cuadrícula, columna a media distancia, busto delante
  scene-depth-gray.png  profundidad en gris de 16 bits a 518x294 (aspecto distinto a propósito), 1 = cerca

Profundidades: pared 0.10..0.25 (se aleja hacia arriba), columna 0.55, busto 0.80..0.95 (redondeado).
"""

import sys
from pathlib import Path

import numpy as np
from PIL import Image


def scene(w: int, h: int):
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    u, v = (x + 0.5) / w, (y + 0.5) / h

    # Pared: cuadrícula azul oscura, más lejos arriba
    depth = 0.10 + 0.15 * v
    grid = ((np.mod(u * 24, 1) < 0.06) | (np.mod(v * 13.5, 1) < 0.06)).astype(np.float64)
    rgb = np.stack([0.10 + 0.15 * grid, 0.13 + 0.20 * grid, 0.22 + 0.30 * grid], -1)

    # Columna a media distancia
    col = (u > 0.12) & (u < 0.24)
    shade = 0.55 + 0.45 * np.cos((u - 0.18) / 0.06 * 1.3)
    rgb[col] = (np.stack([0.75 * shade, 0.45 * shade, 0.25 * shade], -1))[col]
    depth = np.where(col, 0.55, depth)

    # Busto: cabeza (elipse) y hombros (semielipse), redondeado
    ax = w / h
    hx, hy = (u - 0.62) * ax / 0.11, (v - 0.40) / 0.17
    head = hx * hx + hy * hy
    sx, sy = (u - 0.62) * ax / 0.30, (v - 1.02) / 0.36
    shoulders = sx * sx + sy * sy
    bust = np.minimum(head, shoulders)
    inside = bust < 1.0
    round_ = np.sqrt(np.clip(1.0 - bust, 0, 1))
    skin = np.stack([0.85, 0.62, 0.50], -1) * (0.55 + 0.45 * round_)[..., None]
    shirt = np.stack([0.15, 0.55, 0.30], -1) * (0.55 + 0.45 * round_)[..., None]
    body = np.where((shoulders < head)[..., None], shirt, skin)
    rgb[inside] = body[inside]
    depth = np.where(inside, 0.80 + 0.15 * round_, depth)
    return rgb, depth


def main() -> int:
    out = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    out.mkdir(parents=True, exist_ok=True)
    rgb, _ = scene(1280, 720)
    Image.fromarray(np.round(rgb * 255).astype(np.uint8), "RGB").save(out / "scene.png")
    _, d = scene(518, 294)
    Image.fromarray(np.round(d * 65535).astype(np.uint16)).save(out / "scene-depth-gray.png")
    print(out / "scene.png", out / "scene-depth-gray.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
