#!/usr/bin/env python3
"""
Recibe la camara del telefono por USB (adb forward) y la publica como camara virtual
para usarla en Discord (u otro programa).

Uso basico:
    python camara_usb.py                 # camara virtual (necesita OBS instalado)
    python camara_usb.py --preview       # solo ventana de vista previa (para probar)
    python camara_usb.py --rotate 90 --mirror
"""
import argparse
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

import cv2
import numpy as np


# ---------------------------------------------------------------- ADB
def find_adb(custom=None):
    if custom:
        return custom
    found = shutil.which("adb")
    if found:
        return found
    here = Path(__file__).parent
    for p in (here / "platform-tools" / "adb.exe", here / "platform-tools" / "adb"):
        if p.exists():
            return str(p)
    return None


def adb_forward(adb, port):
    r = subprocess.run([adb, "forward", f"tcp:{port}", f"tcp:{port}"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f"adb forward fallo: {r.stderr.strip() or r.stdout.strip()}")


# ---------------------------------------------------------------- Lector MJPEG
class StreamReader(threading.Thread):
    """Lee el stream MJPEG de la app y guarda siempre el ultimo cuadro."""

    def __init__(self, host, port, key=""):
        super().__init__(daemon=True)
        self.host, self.port, self.key = host, port, key
        self.lock = threading.Lock()
        self.frame = None          # (imagen BGR, rotacion en grados)
        self.connected = False
        self._stop = threading.Event()

    def stop(self):
        self._stop.set()

    def run(self):
        while not self._stop.is_set():
            try:
                self._read_stream()
            except Exception:
                pass
            self.connected = False
            time.sleep(1.0)       # reintenta (por si desconectas el cable un momento)

    def _read_stream(self):
        with socket.create_connection((self.host, self.port), timeout=5) as s:
            s.settimeout(10)
            path = "/video" + (f"?key={self.key}" if self.key else "")
            s.sendall(f"GET {path} HTTP/1.1\r\nHost: localhost\r\n\r\n".encode())
            f = s.makefile("rb")
            # cabecera HTTP
            while True:
                line = f.readline()
                if not line:
                    return
                if line in (b"\r\n", b"\n"):
                    break
            self.connected = True
            while not self._stop.is_set():
                line = f.readline()
                if not line:
                    return
                if not line.startswith(b"--frame"):
                    continue
                length, rotation = None, 0
                while True:
                    h = f.readline()
                    if not h:
                        return
                    if h in (b"\r\n", b"\n"):
                        break
                    k, _, v = h.decode("latin1").partition(":")
                    k = k.strip().lower()
                    if k == "content-length":
                        length = int(v.strip())
                    elif k == "x-rotation":
                        rotation = int(v.strip())
                if not length:
                    continue
                data = f.read(length)
                if len(data) < length:
                    return
                img = cv2.imdecode(np.frombuffer(data, np.uint8), cv2.IMREAD_COLOR)
                if img is not None:
                    with self.lock:
                        self.frame = (img, rotation)

    def latest(self):
        with self.lock:
            return self.frame


# ---------------------------------------------------------------- Imagen
ROT = {90: cv2.ROTATE_90_CLOCKWISE, 180: cv2.ROTATE_180, 270: cv2.ROTATE_90_COUNTERCLOCKWISE}


def process(img, auto_rot, extra_rot, mirror, out_w, out_h):
    total = (auto_rot + extra_rot) % 360
    if total in ROT:
        img = cv2.rotate(img, ROT[total])
    if mirror:
        img = cv2.flip(img, 1)
    # ajusta al tamano de salida conservando proporcion (barras negras si hace falta)
    h, w = img.shape[:2]
    scale = min(out_w / w, out_h / h)
    nw, nh = max(1, int(w * scale)), max(1, int(h * scale))
    img = cv2.resize(img, (nw, nh), interpolation=cv2.INTER_AREA if scale < 1 else cv2.INTER_LINEAR)
    canvas = np.zeros((out_h, out_w, 3), np.uint8)
    y0, x0 = (out_h - nh) // 2, (out_w - nw) // 2
    canvas[y0:y0 + nh, x0:x0 + nw] = img
    return canvas


def waiting_frame(out_w, out_h, text):
    img = np.zeros((out_h, out_w, 3), np.uint8)
    cv2.putText(img, text, (40, out_h // 2), cv2.FONT_HERSHEY_SIMPLEX, 1.0, (200, 200, 200), 2)
    return img


# ---------------------------------------------------------------- Main
def main():
    ap = argparse.ArgumentParser(description="Camara del telefono por USB -> camara virtual")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--host", default="127.0.0.1", help="IP del telefono (iPhone: la que muestra la app). Android por USB: dejar por defecto")
    ap.add_argument("--key", default="", help="clave que muestra la app del iPhone")
    ap.add_argument("--adb", help="ruta a adb (si no esta en el PATH)")
    ap.add_argument("--no-adb", action="store_true", help="no ejecutar adb forward (para pruebas)")
    ap.add_argument("--width", type=int, default=1280)
    ap.add_argument("--height", type=int, default=720)
    ap.add_argument("--fps", type=int, default=30)
    ap.add_argument("--rotate", type=int, default=0, choices=[0, 90, 180, 270],
                    help="giro extra en grados (ademas del automatico)")
    ap.add_argument("--mirror", action="store_true", help="efecto espejo")
    ap.add_argument("--preview", action="store_true", help="mostrar ventana en vez de camara virtual")
    ap.add_argument("--dump", metavar="ARCHIVO", help="guarda un cuadro y sale (prueba)")
    args = ap.parse_args()

    if not args.no_adb and args.host == "127.0.0.1":
        adb = find_adb(args.adb)
        if not adb:
            sys.exit("No encuentro adb. Instala 'platform-tools' de Android o usa --adb RUTA.")
        try:
            adb_forward(adb, args.port)
        except RuntimeError as e:
            sys.exit(f"{e}\nRevisa: cable USB, depuracion USB activada y autorizar este PC en el telefono.")
        print("USB listo (adb forward activo).")

    reader = StreamReader(args.host, args.port, args.key)
    reader.start()

    if args.dump:
        for _ in range(100):
            fr = reader.latest()
            if fr:
                img, rot = fr
                out = process(img, rot, args.rotate, args.mirror, args.width, args.height)
                cv2.imwrite(args.dump, out)
                print(f"cuadro guardado en {args.dump} (rotacion automatica: {rot})")
                return
            time.sleep(0.1)
        sys.exit("No llego ningun cuadro. Abre la app en el telefono.")

    cam = None
    if not args.preview:
        try:
            import pyvirtualcam
            cam = pyvirtualcam.Camera(width=args.width, height=args.height, fps=args.fps,
                                      fmt=pyvirtualcam.PixelFormat.BGR)
            print(f"Camara virtual activa: {cam.device}")
            print("En Discord: Ajustes > Voz y video > Camara > elige esa camara.")
        except Exception as e:
            sys.exit(f"No se pudo crear la camara virtual: {e}\n"
                     "Instala OBS Studio (trae 'OBS Virtual Camera') o usa --preview para probar.")

    print("Pulsa Ctrl+C (o 'q' en la ventana) para salir.")
    last_good = None
    try:
        while True:
            fr = reader.latest()
            if fr:
                img, rot = fr
                last_good = process(img, rot, args.rotate, args.mirror, args.width, args.height)
                out = last_good
            elif last_good is not None:
                out = last_good
            else:
                out = waiting_frame(args.width, args.height, "Abre la app en el telefono...")

            if cam:
                cam.send(out)
                cam.sleep_until_next_frame()
            else:
                cv2.imshow("Camara USB (q para salir)", out)
                if cv2.waitKey(int(1000 / args.fps)) & 0xFF == ord("q"):
                    break
    except KeyboardInterrupt:
        pass
    finally:
        reader.stop()
        if cam:
            cam.close()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
