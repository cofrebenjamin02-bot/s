#!/usr/bin/env python3
"""Simula la app del telefono (mismo protocolo) para probar el script del PC sin celular."""
import socket, threading, time, sys
import cv2, numpy as np

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
ROT = int(sys.argv[2]) if len(sys.argv) > 2 else 0
KEY = sys.argv[3] if len(sys.argv) > 3 else ''

def make_frame(t):
    img = np.zeros((720, 1280, 3), np.uint8)
    img[:] = (40, 20, 60)
    x = int((np.sin(t) * 0.5 + 0.5) * 1100) + 60
    cv2.circle(img, (x, 360), 60, (0, 180, 255), -1)
    cv2.putText(img, f"TELEFONO SIMULADO  t={t:5.1f}s", (40, 80), cv2.FONT_HERSHEY_SIMPLEX, 1.4, (255, 255, 255), 3)
    cv2.putText(img, "F", (60, 680), cv2.FONT_HERSHEY_SIMPLEX, 4, (0, 255, 0), 8)   # marca de orientacion
    return img

def handle(c):
    try:
        f = c.makefile("rb")
        first = f.readline().decode('latin1')
        while f.readline() not in (b"\r\n", b"\n", b""):
            pass
        if KEY and f"key={KEY}" not in first:
            c.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); return
        c.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=frame\r\nConnection: close\r\n\r\n")
        t0 = time.time()
        while True:
            ok, jpg = cv2.imencode(".jpg", make_frame(time.time() - t0), [cv2.IMWRITE_JPEG_QUALITY, 80])
            data = jpg.tobytes()
            c.sendall(b"--frame\r\nContent-Type: image/jpeg\r\nContent-Length: %d\r\nX-Rotation: %d\r\n\r\n" % (len(data), ROT) + data + b"\r\n")
            time.sleep(1 / 30)
    except Exception:
        pass
    finally:
        c.close()

s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", PORT)); s.listen(4)
print(f"Telefono simulado en 127.0.0.1:{PORT} (rotacion {ROT})")
while True:
    c, _ = s.accept(); threading.Thread(target=handle, args=(c,), daemon=True).start()
