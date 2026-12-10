"""Mapa de profundidad local con Depth Anything V2 Small (ONNX), con los 16 bits completos.

El demo web guarda la disparidad como enteros sin normalizar (unos cientos de niveles). Aquí la
salida del modelo se toma en float, se normaliza y se empaqueta según el Depth Contract v1, así que
el mapa usa todo el rango de 0 a 65535.

Uso (entorno con onnxruntime: F:\\envs\\schnusky-depth):
  F:\\envs\\schnusky-depth\\python.exe depth_local.py <foto> [--max-side 1024] [--input-size 518] [--cpu]

Escribe <foto>.depth.png y <foto>.depth.json (metadatos de §8) junto a la foto e imprime depth_size.
Modelo: onnx-community/depth-anything-v2-small, onnx/model.onnx (Apache-2.0). Ruta por defecto en
--model o en la variable SCHNUSKY_DEPTH_MODEL.
"""

import argparse
import datetime
import hashlib
import json
import os
import sys
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from encode_depth import decode, encode  # noqa: E402

CONTRACT_VERSION = 1
MODEL_ID = "depth-anything-v2-small"
MODEL_LICENSE = "Apache-2.0"
DEFAULT_MODEL = os.environ.get("SCHNUSKY_DEPTH_MODEL",
                               r"F:\envs\schnusky-depth\models\depth-anything-v2-small.onnx")
MEAN = np.array([0.485, 0.456, 0.406], dtype=np.float32)
STD = np.array([0.229, 0.224, 0.225], dtype=np.float32)


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def model_input(img: Image.Image, size: int) -> np.ndarray:
    """Como el Resize oficial: el lado menor llega a `size`, ambos lados múltiplos de 14 hacia arriba."""
    w, h = img.size
    scale = max(size / w, size / h)
    nw = max(14, int(np.ceil(w * scale / 14.0)) * 14)
    nh = max(14, int(np.ceil(h * scale / 14.0)) * 14)
    x = np.asarray(img.resize((nw, nh), Image.Resampling.BICUBIC), dtype=np.float32) / 255.0
    x = (x - MEAN) / STD
    return x.transpose(2, 0, 1)[None].astype(np.float32)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("photo", type=Path)
    ap.add_argument("--model", type=Path, default=Path(DEFAULT_MODEL))
    ap.add_argument("--input-size", type=int, default=518, help="lado menor que ve el modelo (múltiplo de 14)")
    ap.add_argument("--max-side", type=int, default=1024, help="lado mayor del mapa final")
    ap.add_argument("--cpu", action="store_true", help="no usar DirectML")
    args = ap.parse_args()

    if not args.model.exists():
        print(f"error: no está el modelo en {args.model}", file=sys.stderr)
        return 1
    providers = ["CPUExecutionProvider"] if args.cpu else ["DmlExecutionProvider", "CPUExecutionProvider"]
    sess = ort.InferenceSession(str(args.model), providers=providers)

    img = Image.open(args.photo).convert("RGB")
    pw, ph = img.size
    x = model_input(img, args.input_size)
    t0 = time.perf_counter()
    disp = sess.run(None, {sess.get_inputs()[0].name: x})[0][0].astype(np.float64)
    ms = (time.perf_counter() - t0) * 1000

    # Disparidad relativa (más alto = más cerca): normalizar a 0..1, 1 = cerca (§3)
    lo, hi = float(disp.min()), float(disp.max())
    d = (disp - lo) / max(hi - lo, 1e-12)

    # Tamaño final con el aspecto exacto de la foto (§3); bilineal en float, sin halos
    side = min(args.max_side, max(pw, ph))
    w, h = (side, max(1, round(side * ph / pw))) if pw >= ph else (max(1, round(side * pw / ph)), side)
    d = np.asarray(Image.fromarray(d.astype(np.float32), "F").resize((w, h), Image.Resampling.BILINEAR),
                   dtype=np.float64).clip(0.0, 1.0)

    out = args.photo.with_name(args.photo.stem + ".depth.png")
    encode(d).save(out, optimize=True)
    levels = len(np.unique(np.round(decode(out) * 65535)))
    meta = {
        "contract_version": CONTRACT_VERSION,
        "source_sha256": sha256(args.photo),
        "source_size": [pw, ph],
        "depth_size": [w, h],
        "depth_max_side": args.max_side,
        "model_id": MODEL_ID,
        "model_sha256": sha256(args.model),
        "model_license": MODEL_LICENSE,
        "input_size": args.input_size,
        "encoding": "rg16-packed",
        "near": 1.0,
        "refined_edges": False,
        "created_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    out.with_suffix(".json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
    print(out)
    print(f"depth_size = {w} x {h}   (foto {pw}x{ph}, modelo {x.shape[3]}x{x.shape[2]} en {ms:.0f} ms, "
          f"{sess.get_providers()[0]}, {levels} niveles distintos)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
