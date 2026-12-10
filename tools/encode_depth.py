"""Productor manual del Depth Contract v1 (Hito 1).

Convierte un mapa de profundidad en escala de grises (de cualquier herramienta: Depth Anything,
Blender, Photoshop...) en el formato del contrato y lo guarda junto a la foto como <foto>.depth.png:

  - RGBA de 8 bits, d16 = round(d * 65535), R = byte alto, G = byte bajo, B = 0, A = 255 (§4)
  - misma relación de aspecto que la foto: se reescala si hace falta (§3)
  - sin chunks de color (iCCP, gAMA, sRGB)
  - normalizado a 0..1 por imagen; 1 = cerca (§3). --invert si la herramienta usa 1 = lejos

Uso:
  python -I encode_depth.py <foto> <profundidad_gris> [--invert] [--no-normalize] [--max-side N]
  python -I encode_depth.py --decode <foto.depth.png> <salida_gris16.png>   (para revisar un mapa)

Imprime el tamaño final, que es el valor de depth_size (§5).
"""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ASPECT_TOLERANCE = 0.005  # ±0.5 % (§3)


def load_gray(path: Path) -> np.ndarray:
    """Escala de grises en float64 0..1, respetando 16 bits si el archivo los tiene."""
    im = Image.open(path)
    if im.mode in ("I;16", "I;16B", "I;16L", "I"):
        a = np.asarray(im, dtype=np.float64)
        top = 65535.0 if a.max() > 255 else 255.0
        return np.clip(a / top, 0.0, 1.0)
    if im.mode == "F":
        return np.asarray(im, dtype=np.float64)  # se normaliza después
    return np.asarray(im.convert("L"), dtype=np.float64) / 255.0


def encode(d: np.ndarray) -> Image.Image:
    d16 = np.round(np.clip(d, 0.0, 1.0) * 65535.0).astype(np.uint32)
    rgba = np.zeros(d.shape + (4,), dtype=np.uint8)
    rgba[..., 0] = d16 >> 8
    rgba[..., 1] = d16 & 0xFF
    rgba[..., 3] = 255
    return Image.fromarray(rgba, "RGBA")


def decode(path: Path) -> np.ndarray:
    a = np.asarray(Image.open(path).convert("RGBA"), dtype=np.uint32)
    if (a[..., 3] != 255).any():
        print("aviso: el mapa tiene alfa distinto de 255; OBS lo corrompe (§4)", file=sys.stderr)
    return ((a[..., 0] << 8) | a[..., 1]).astype(np.float64) / 65535.0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("photo", type=Path)
    ap.add_argument("depth", type=Path)
    ap.add_argument("--invert", action="store_true", help="la herramienta usa 1 = lejos")
    ap.add_argument("--no-normalize", action="store_true", help="no estirar a 0..1")
    ap.add_argument("--max-side", type=int, default=0, help="limitar el lado mayor del mapa (0 = sin límite)")
    ap.add_argument("--decode", action="store_true", help="photo=mapa del contrato, depth=salida gris de 16 bits")
    ap.add_argument("-o", "--output", type=Path, help="por defecto <foto sin extensión>.depth.png")
    args = ap.parse_args()

    if args.decode:
        d = decode(args.photo)
        Image.fromarray(np.round(d * 65535).astype(np.uint16)).save(args.depth)
        print(f"{args.depth}: {d.shape[1]}x{d.shape[0]}, d de {d.min():.4f} a {d.max():.4f}")
        return 0

    pw, ph = Image.open(args.photo).size
    d = load_gray(args.depth)
    if args.invert:
        d = 1.0 - d
    if not args.no_normalize:
        lo, hi = float(d.min()), float(d.max())
        if hi - lo < 1e-9:
            print("error: el mapa es plano, no tiene profundidad", file=sys.stderr)
            return 1
        d = (d - lo) / (hi - lo)

    # Tamaño de salida: la resolución del mapa, con el aspecto exacto de la foto (§3)
    dh, dw = d.shape
    side = max(dw, dh)
    if args.max_side:
        side = min(side, args.max_side)
    if pw >= ph:
        w = side
        h = max(1, round(side * ph / pw))
    else:
        h = side
        w = max(1, round(side * pw / ph))
    # Bilineal y no bicúbico: el bicúbico se pasa de los valores en los bordes y fabrica halos de profundidad
    if (w, h) != (dw, dh):
        d = np.asarray(Image.fromarray(d.astype(np.float32), "F").resize((w, h), Image.Resampling.BILINEAR),
                       dtype=np.float64)
        d = np.clip(d, 0.0, 1.0)
    err = (w / h) / (pw / ph) - 1.0
    if abs(err) > ASPECT_TOLERANCE:
        print(f"error: aspecto {err:+.2%} fuera de tolerancia (foto {pw}x{ph}, mapa {w}x{h})", file=sys.stderr)
        return 1

    out = args.output or args.photo.with_suffix("").with_name(args.photo.stem + ".depth.png")
    encode(d).save(out, optimize=True)  # PIL no escribe gAMA/sRGB/iCCP si no se le piden
    back = decode(out)
    exact = np.abs(back - np.round(np.clip(d, 0, 1) * 65535) / 65535).max()
    print(f"{out}")
    print(f"depth_size = {w} x {h}   (foto {pw}x{ph}, aspecto {err:+.3%}, ida y vuelta: error {exact:.1e})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
