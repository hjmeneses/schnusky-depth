"""Video con su mapa de profundidad al lado, para usarlo en OBS sin calcular nada en vivo.

Calcula la profundidad de cada cuadro con Depth Anything V2 Small (ONNX), la estabiliza entre cuadros y escribe
un video del doble de ancho: la imagen a la izquierda y el mapa en gris a la derecha (blanco = cerca, §8 del
Depth Contract). Al ir en el mismo archivo no se pueden desfasar. En OBS: fuente multimedia + filtro Schnusky FX,
con "Profundidad en el video" en "A la derecha de la imagen".

Uso (Python con onnxruntime o onnxruntime-directml, numpy y Pillow; ffmpeg y ffprobe en el PATH):
  python depth_video.py <video> [salida.mp4] [--start 0] [--duration 0] [--layout right|below] [--ten-bit]
                        [--input-size 518] [--fps 0] [--crf 18] [--cpu] [--threads 0] [--no-smooth]

Tarda: unos 2 s por cuadro en un procesador de 6 núcleos. Si se interrumpe, el mismo comando sigue donde iba.
Modelo: onnx-community/depth-anything-v2-small, onnx/model.onnx (Apache-2.0). Ruta en --model o en la variable
SCHNUSKY_DEPTH_MODEL.
"""

import argparse
import json
import os
import subprocess
import sys
import time
from fractions import Fraction
from pathlib import Path

import numpy as np
from PIL import Image

DEFAULT_MODEL = os.environ.get("SCHNUSKY_DEPTH_MODEL", "depth-anything-v2-small.onnx")
MEAN = np.array([0.485, 0.456, 0.406], np.float32)
STD = np.array([0.229, 0.224, 0.225], np.float32)
COMMON_FPS = [Fraction(24000, 1001), Fraction(24), Fraction(25), Fraction(30000, 1001), Fraction(30), Fraction(50),
              Fraction(60000, 1001), Fraction(60)]
BT709 = ["-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv"]


def probe(path: Path) -> dict:
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_streams", "-of", "json", str(path)],
                         capture_output=True, text=True, encoding="utf-8")
    streams = json.loads(out.stdout or "{}").get("streams") or []
    if not streams:
        raise SystemExit(f"error: no se pudo leer el video de {path}\n{out.stderr.strip()}")
    s = streams[0]
    w, h = s["width"], s["height"]
    # Los celulares graban acostado y anotan el giro; ffmpeg entrega el cuadro ya girado
    if any(abs(int(d.get("rotation", 0))) % 180 == 90 for d in s.get("side_data_list", [])):
        w, h = h, w
    fps = Fraction(s["r_frame_rate"])
    if fps > 61 or fps <= 0:  # cuadros variables: la velocidad común más cercana al promedio
        avg = s.get("avg_frame_rate", "30/1")
        avg = Fraction(avg) if not avg.endswith("/0") else Fraction(30)
        fps = min(COMMON_FPS, key=lambda f: abs(f - avg))
    return {"w": w & ~1, "h": h & ~1, "fps": fps, "hdr": s.get("color_transfer") in ("smpte2084", "arib-std-b67")}


def cut_args(a) -> list:
    return (["-ss", str(a.start)] if a.start else []) + (["-t", str(a.duration)] if a.duration else [])


def frames(a, w: int, h: int, pix: str):
    """Los cuadros reducidos a w x h, con los mismos cortes y velocidad que el video final."""
    n = w * h * (3 if pix == "rgb24" else 1)
    p = subprocess.Popen(["ffmpeg", "-v", "error", *cut_args(a), "-i", str(a.video), "-map", "0:v:0", "-vf",
                          f"fps={a.fps},scale={w}:{h}:flags=bicubic", "-fps_mode", "passthrough", "-f", "rawvideo",
                          "-pix_fmt", pix, "-"], stdout=subprocess.PIPE)
    try:
        while len(b := p.stdout.read(n)) == n:
            yield np.frombuffer(b, np.uint8).reshape((h, w, 3) if pix == "rgb24" else (h, w))
    finally:
        p.stdout.close()
        p.wait()


def infer(a, raw: Path, w: int, h: int) -> int:
    """Escribe la disparidad de cada cuadro en raw (float16) y devuelve cuántos hay. Sigue donde se quedó."""
    import onnxruntime as ort

    size = w * h * 2
    done = raw.stat().st_size // size if raw.exists() else 0
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = a.threads
    prov = ["CPUExecutionProvider"] if a.cpu else ["DmlExecutionProvider", "CUDAExecutionProvider", "CPUExecutionProvider"]
    sess = ort.InferenceSession(str(a.model), opts, providers=[p for p in prov if p in ort.get_available_providers()])
    name = sess.get_inputs()[0].name
    print(f"modelo a {w}x{h} con {sess.get_providers()[0]}" + (f", sigue en el cuadro {done}" if done else ""), flush=True)
    n, t0 = 0, time.time()
    with open(raw, "r+b" if raw.exists() else "wb") as out:
        out.truncate(done * size)
        out.seek(done * size)
        for n, f in enumerate(frames(a, w, h, "rgb24"), 1):
            if n <= done:
                continue
            x = ((f.astype(np.float32) / 255 - MEAN) / STD).transpose(2, 0, 1)[None]
            out.write(sess.run(None, {name: x})[0][0].astype("<f2").tobytes())
            if (n - done) % 30 == 1:
                print(f"  cuadro {n}, {(time.time() - t0) / (n - done):.2f} s por cuadro", flush=True)
    return n


def fit(x: np.ndarray, y: np.ndarray) -> tuple:
    """Escala y desplazamiento que llevan x a y. Descarta lo que más cambió: es lo que se movió."""
    x, y = x.ravel()[::7].astype(np.float64), y.ravel()[::7].astype(np.float64)
    keep, s, t = np.ones(x.size, bool), 1.0, 0.0
    for _ in range(6):
        a, b = x[keep], y[keep]
        if a.std() < 1e-6 or b.std() < 1e-6:
            return 1.0, float(b.mean() - a.mean())
        # razón de desviaciones y no mínimos cuadrados, que con ruido siempre encoge y se acumula cuadro a cuadro
        s = b.std() / a.std()
        t = b.mean() - s * a.mean()
        err = np.abs(s * x + t - y)
        keep = err <= max(np.percentile(err, 70), 1e-6)
    return float(s), float(t)


def is_cut(prev: np.ndarray, cur: np.ndarray) -> bool:
    """¿Cambió la toma? Los cuadros chicos ya no se parecen (una cámara en movimiento todavía sí)."""
    a, b = (np.asarray(Image.fromarray(g).resize((32, 18), Image.Resampling.BOX), np.float32).ravel() for g in (prev, cur))
    a, b = a - a.mean(), b - b.mean()
    norm = float(np.sqrt((a * a).sum() * (b * b).sum()))
    return norm > 1e-3 and float((a * b).sum()) / norm < 0.4


def smooth(a, raw: Path, out: Path, n: int, w: int, h: int) -> np.ndarray:
    """Quita el parpadeo. El modelo ve cada cuadro por separado y su escala baila: se alinea cada cuadro con el
    anterior y se promedia donde la imagen no cambió. Devuelve el rango (mínimo, máximo) de cada cuadro: el mismo
    para toda la toma, para que nadie cambie de distancia porque otro se acercó."""
    src = np.memmap(raw, "<f2", "r", shape=(n, h, w))
    dst = np.memmap(out, "<f2", "w+", shape=(n, h, w))
    shots, samples, prev, prev_g = [0], [], None, None
    leak = 1.0 / (3.0 * float(a.fps))  # vuelve poco a poco a la escala del modelo, para no desviarse en tomas largas
    for i, g in enumerate(frames(a, w, h, "gray")):
        if i >= n:
            break
        d = src[i].astype(np.float32)
        if prev is not None and is_cut(prev_g, g):
            shots.append(i)
            prev = None
        if prev is not None:
            s, t = fit(d, prev)
            d = s ** (1 - leak) * d + t * (1 - leak)
            q = np.abs(g.astype(np.float32) - prev_g)
            q = Image.fromarray(q).resize((max(1, w // 8), max(1, h // 8)), Image.Resampling.BOX)
            m = 0.6 * np.exp(-((np.asarray(q.resize((w, h), Image.Resampling.BILINEAR)) / 6.0) ** 2))
            d = ((1 - m) * d + m * prev).astype(np.float32)
        dst[i] = d
        samples.append(d[::8, ::8].astype(np.float32))
        prev, prev_g = d, g.copy()
    dst.flush()
    limits = np.empty((n, 2), np.float32)
    for k, i0 in enumerate(shots):
        i1 = shots[k + 1] if k + 1 < len(shots) else n
        limits[i0:i1] = np.percentile(np.stack(samples[i0:i1]), [0.1, 99.9])
    print(f"estabilizado: {n} cuadros en {len(shots)} toma(s)", flush=True)
    return limits


def encode(a, info: dict, depth: Path, limits: np.ndarray, n: int, w: int, h: int) -> int:
    W, H, fps = info["w"], info["h"], a.fps
    pix = "yuv420p10le" if a.ten_bit else "yuv420p"
    one = 4 if a.ten_bit else 1
    wide = (W * 2 if a.layout == "right" else W, H if a.layout == "right" else H * 2)
    # H.264 se decodifica en cualquier tarjeta, pero solo hasta 4096 px y con 8 bits
    codec = (["-c:v", "libx265", "-x265-params", "log-level=none", "-tag:v", "hvc1"] if a.ten_bit or max(wide) > 4096
             else ["-c:v", "libx264"])
    stack = "hstack" if a.layout == "right" else "vstack"
    # El cuadro n de la imagen va con el n del mapa, por número y no por tiempo: los WebM redondean sus tiempos y
    # el mapa se corría un cuadro. El mapa entra ya en YUV y etiquetado, para que ffmpeg no lo convierta.
    graph = (f"[0:v:0]fps={fps},setpts=N/({fps})/TB,scale={W}:{H}:out_color_matrix=bt709:out_range=tv,format={pix},setsar=1[i];"
             f"[1:v]setpts=N/({fps})/TB,setsar=1[d];[i][d]{stack}=shortest=1[v]")
    p = subprocess.Popen(["ffmpeg", "-v", "error", "-y", *cut_args(a), "-i", str(a.video), "-f", "rawvideo", "-pix_fmt", pix,
                          "-s", f"{W}x{H}", "-r", str(fps), *BT709, "-i", "-", "-filter_complex", graph, "-map", "[v]",
                          "-map", "0:a:0?", *codec, "-crf", str(a.crf), "-pix_fmt", pix, *BT709, "-c:a", "aac", "-b:a",
                          "192k", "-movflags", "+faststart", str(a.output)], stdin=subprocess.PIPE)
    src = np.memmap(depth, "<f2", "r", shape=(n, h, w))
    kind = "<u2" if a.ten_bit else np.uint8
    chroma = np.full(W * H // 2, 128 * one, kind).tobytes()
    try:
        for i in range(n):
            lo, hi = limits[i]
            d = np.clip((src[i].astype(np.float32) - lo) / max(hi - lo, 1e-6), 0, 1)
            d = np.asarray(Image.fromarray(d).resize((W, H), Image.Resampling.BILINEAR))
            p.stdin.write(np.round((16 + 219 * d) * one).astype(kind).tobytes() + chroma)
        p.stdin.close()
    except (BrokenPipeError, OSError):
        pass
    return p.wait()


def low_priority() -> None:
    """Para poder seguir usando la computadora mientras calcula."""
    if sys.platform == "win32":
        import ctypes

        k = ctypes.windll.kernel32
        k.GetCurrentProcess.restype = ctypes.c_void_p
        k.SetPriorityClass(ctypes.c_void_p(k.GetCurrentProcess()), 0x4000)
    else:
        os.nice(10)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("video", type=Path)
    ap.add_argument("output", type=Path, nargs="?", help="por defecto, <video>.depth.mp4 junto al video")
    ap.add_argument("--start", type=float, default=0, help="segundo donde empieza")
    ap.add_argument("--duration", type=float, default=0, help="segundos; 0 = hasta el final")
    ap.add_argument("--layout", choices=["right", "below"], default="right", help="dónde va el mapa")
    ap.add_argument("--ten-bit", action="store_true", help="HEVC de 10 bits: más niveles, el doble de costo al reproducir")
    ap.add_argument("--fps", type=Fraction, default=Fraction(0), help="0 = la del video")
    ap.add_argument("--crf", type=int, default=18, help="calidad; menos es mejor")
    ap.add_argument("--model", type=Path, default=Path(DEFAULT_MODEL))
    ap.add_argument("--input-size", type=int, default=518, help="lado menor que ve el modelo; 392 tarda la mitad")
    ap.add_argument("--cpu", action="store_true", help="no usar la tarjeta de video")
    ap.add_argument("--threads", type=int, default=0, help="hilos del procesador; 0 = automático")
    ap.add_argument("--no-smooth", action="store_true", help="sin estabilizar (para comparar)")
    a = ap.parse_args()

    for path, what in ((a.video, "el video"), (a.model, "el modelo")):
        if not path.exists():
            print(f"error: no está {what} en {path}", file=sys.stderr)
            return 1
    a.output = a.output or a.video.with_name(a.video.stem + ".depth.mp4")
    if a.output.resolve() == a.video.resolve():
        print("error: la salida es el mismo video", file=sys.stderr)
        return 1
    low_priority()
    info = probe(a.video)
    a.fps = a.fps or info["fps"]
    if info["hdr"]:
        print("aviso: el video es HDR y se trata como SDR; conviértelo antes para conservar sus colores", file=sys.stderr)

    scale = a.input_size / min(info["w"], info["h"])
    w, h = (int(np.ceil(v * scale / 14)) * 14 for v in (info["w"], info["h"]))

    # Lo calculado queda en disco hasta terminar; solo se reutiliza si todo es igual
    raw, tmp, key_file = (a.output.with_suffix(e) for e in (".raw.tmp", ".smooth.tmp", ".key.tmp"))
    st = a.video.stat()
    key = json.dumps([str(a.video.resolve()), st.st_size, st.st_mtime, a.start, a.duration, str(a.fps), w, h, a.model.name])
    if not key_file.exists() or key_file.read_text(encoding="utf-8") != key:
        raw.unlink(missing_ok=True)
        key_file.write_text(key, encoding="utf-8")

    print(f"{info['w']}x{info['h']} a {float(a.fps):.2f} fps -> {a.output}")
    n = infer(a, raw, w, h)
    if not n:
        print("error: el video no entregó ningún cuadro", file=sys.stderr)
        return 1
    if a.no_smooth:
        d = np.memmap(raw, "<f2", "r", shape=(n, h, w))
        limits = np.stack([(np.float32(f.min()), np.float32(f.max())) for f in d])
        del d
        code = encode(a, info, raw, limits, n, w, h)
    else:
        limits = smooth(a, raw, tmp, n, w, h)
        code = encode(a, info, tmp, limits, n, w, h)
    if code:
        print(f"error: ffmpeg terminó con {code}; lo calculado se conserva para reintentar", file=sys.stderr)
        return code
    for f in (raw, tmp, key_file):
        f.unlink(missing_ok=True)
    print(f"listo: {a.output} ({a.output.stat().st_size / 1e6:.1f} MB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
