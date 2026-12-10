"""Mapas de prueba para el Depth Contract v1. PNG escritos a mano: solo IHDR/IDAT/IEND
(o los chunks que se agregan a propósito), para controlar exactamente lo que llega a OBS."""
import math
import random
import struct
import sys
import zlib
from pathlib import Path

W = H = 256
out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)


def chunk(kind, data):
    c = struct.pack(">I", len(data)) + kind + data
    return c + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def write_png(path, rows, bit_depth=8, extra=()):
    ihdr = struct.pack(">IIBBBBB", W, H, bit_depth, 6, 0, 0, 0)  # RGBA
    raw = b"".join(b"\x00" + r for r in rows)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
    for kind, payload in extra:
        data += chunk(kind, payload)
    data += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    path.write_bytes(data)


def packed(d16_of, alpha=255, extra=()):
    rows = []
    for y in range(H):
        r = bytearray()
        for x in range(W):
            d = d16_of(x, y)
            r += bytes((d >> 8, d & 0xFF, 0, alpha))
        rows.append(bytes(r))
    return rows


def bytes_map(x, y):
    # R = y, G = x: todas las combinaciones de byte alto y bajo
    return y * 256 + x


rng = random.Random(1234)
noise = [[rng.randrange(65536) for _ in range(W)] for _ in range(H)]


def smooth(x, y):
    v = 0.5 + 0.25 * math.sin(x / 23.0) * math.cos(y / 31.0) + 0.2 * math.sin((x + 2 * y) / 57.0)
    return max(0, min(65535, round(v * 65535)))


write_png(out / "bytes.depth.png", packed(bytes_map))
write_png(out / "bytes-alpha254.depth.png", packed(bytes_map, alpha=254))
write_png(out / "bytes-alpha128.depth.png", packed(bytes_map, alpha=128))
# gAMA 1/2.2 + sRGB + cHRM: lo que un editor de imágenes suele agregar
write_png(
    out / "bytes-gamma.depth.png",
    packed(bytes_map),
    extra=[(b"gAMA", struct.pack(">I", 45455)), (b"sRGB", b"\x00")],
)
write_png(out / "noise.depth.png", packed(lambda x, y: noise[y][x]))
write_png(out / "smooth.depth.png", packed(smooth))

# PNG RGBA de 16 bits nativo, profundidad en R (para V1)
rows16 = []
for y in range(H):
    r = bytearray()
    for x in range(W):
        r += struct.pack(">HHHH", bytes_map(x, y), 0, 0, 65535)
    rows16.append(bytes(r))
write_png(out / "bytes-native16.png", rows16, bit_depth=16)
print("ok", sorted(p.name for p in out.iterdir()))
