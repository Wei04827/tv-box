#!/usr/bin/env python3
"""把 shairport-sync 的歌曲資訊轉成影音盒看得懂的網址（只用標準函式庫，只開給本機）

  python3 airplay_info.py [--pipe /tmp/shairport-sync-metadata] [--port 8787]

  GET /api/air               {"playing","title","artist","album","cover_id","from"}
  GET /api/aircover?i=<id>   目前這首的封面圖
"""
import argparse, base64, hashlib, json, re, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

ITEM = re.compile(rb"<item><type>([0-9a-f]{8})</type><code>([0-9a-f]{8})</code><length>\d+</length>"
                  rb"(?:\s*<data encoding=\"base64\">\s*([^<]*)</data>)?\s*</item>")
LOCK = threading.Lock()
AIR = {"playing": False, "title": "", "artist": "", "album": "", "cover_id": "", "from": ""}
COVER = b""
last_title, last_pict = "", 0.0


def item(typ, code, data):
    global COVER, last_title, last_pict
    text = data.decode("utf-8", "replace")
    if typ == b"core":
        if code == b"minm":
            AIR["title"] = text
            if text != last_title:                    # 換歌：舊封面不能留著（剛剛才收到的除外）
                last_title = text
                if time.time() - last_pict > 3:
                    COVER = b""; AIR["cover_id"] = ""
        elif code == b"asar": AIR["artist"] = text
        elif code == b"asal": AIR["album"] = text
    elif typ == b"ssnc":
        if code in (b"pbeg", b"prsm"): AIR["playing"] = True
        elif code in (b"pend", b"pfls"): AIR["playing"] = False
        elif code == b"PICT" and data:
            last_pict = time.time(); COVER = data
            AIR["cover_id"] = hashlib.md5(data).hexdigest()[:8]
        elif code == b"snam": AIR["from"] = " ".join(text.split())
        elif code == b"mdst": AIR["title"] = AIR["artist"] = AIR["album"] = ""


def read_pipe(path):
    while True:
        try:
            with open(path, "rb") as f:               # 等 shairport-sync 寫入
                buf = b""
                while chunk := f.read1(65536):
                    buf += chunk
                    while m := ITEM.search(buf):
                        buf = buf[m.end():]
                        with LOCK:
                            item(bytes.fromhex(m[1].decode()), bytes.fromhex(m[2].decode()), base64.b64decode(m[3] or b""))
                    if len(buf) > 8_000_000:
                        buf = b""
        except (OSError, ValueError):
            pass
        time.sleep(1)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        path = urlparse(self.path).path
        with LOCK:
            info, cover = dict(AIR), COVER
        if path == "/api/air":
            self.reply(200, "application/json; charset=utf-8", json.dumps(info, ensure_ascii=False).encode())
        elif path == "/api/aircover" and cover:
            self.reply(200, "image/png" if cover.startswith(b"\x89PNG") else "image/jpeg", cover)
        else:
            self.reply(404, "text/plain", b"not found")

    def reply(self, status, kind, body):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--pipe", default="/tmp/shairport-sync-metadata")
    ap.add_argument("--port", type=int, default=8787)
    a = ap.parse_args()
    threading.Thread(target=read_pipe, args=(a.pipe,), daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()
