#!/usr/bin/env python3
from __future__ import annotations
import argparse
import base64
import hashlib
import os
import re
import urllib.error
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

def _maybe_capture_tss_ticket(body: bytes) -> None:
    root_dir = Path(os.getcwd())
    ctrl = root_dir / ".tss_hash_out"
    out_path = os.environ.get("YIGITZRA1N_TSS_HASH_OUT", "").strip()
    if not out_path and ctrl.is_file():
        out_path = ctrl.read_text(encoding="utf-8", errors="ignore").strip()
    if not out_path or b"<key>ApImg4Ticket</key>" not in body:
        return
    m = re.search(rb"<key>ApImg4Ticket</key>\s*<data>\s*([A-Za-z0-9+/=\s]+?)\s*</data>", body)
    if not m:
        return
    try:
        raw = base64.b64decode(re.sub(rb"\s+", b"", m.group(1)))
    except Exception:
        return
    if len(raw) >= 64:
        sha1_hex = hashlib.sha1(raw).hexdigest().upper()
        try:
            op = Path(out_path)
            existing = op.read_text(encoding="utf-8", errors="ignore").splitlines() if op.is_file() else []
            if sha1_hex not in existing:
                with op.open("a", encoding="utf-8") as fh:
                    fh.write(f"{sha1_hex}\n")
        except Exception:
            pass

class RangeHandler(SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        if os.environ.get("LOCAL_SERVER_VERBOSE") == "1":
            super().log_message(fmt, *args)

    def _read_post_body(self) -> bytes:
        te = (self.headers.get("Transfer-Encoding") or "").lower()
        if "chunked" in te:
            chunks = []
            while True:
                sz_line = self.rfile.readline()
                if not sz_line:
                    break
                sz_hex = sz_line.split(b";", 1)[0].strip()
                if not sz_hex:
                    break
                sz = int(sz_hex, 16)
                if sz == 0:
                    while True:
                        tr = self.rfile.readline()
                        if not tr or tr in (b"\r\n", b"\n"):
                            break
                    break
                chunks.append(self.rfile.read(sz))
                self.rfile.read(2)
            return b"".join(chunks)
        try:
            clen = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            clen = 0
        return self.rfile.read(clen) if clen > 0 else b""

    def _serve_file(self, send_body: bool):
        path = self.translate_path(self.path.split("?", 1)[0])
        if not os.path.isfile(path):
            self.send_error(404)
            return
        fsize = os.path.getsize(path)
        rng = self.headers.get("Range")
        if rng:
            m = re.match(r"bytes=(\d+)-(\d*)", rng)
            if m:
                start = int(m.group(1))
                end = int(m.group(2)) if m.group(2) else fsize - 1
                if end >= fsize:
                    end = fsize - 1
                length = max(0, end - start + 1)
                self.send_response(206)
                self.send_header("Content-Type", "application/octet-stream")
                self.send_header("Accept-Ranges", "bytes")
                self.send_header("Content-Range", f"bytes {start}-{end}/{fsize}")
                self.send_header("Content-Length", str(length))
                self.send_header("Connection", "close")
                self.end_headers()
                if send_body:
                    with open(path, "rb") as f:
                        f.seek(start)
                        remaining = length
                        while remaining > 0:
                            chunk = f.read(min(65536, remaining))
                            if not chunk:
                                break
                            self.wfile.write(chunk)
                            remaining -= len(chunk)
                return

        self.send_response(200)
        self.send_header("Content-Type", "application/json" if "/device/" in self.path else "application/octet-stream")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(fsize))
        self.send_header("Connection", "close")
        self.end_headers()
        if send_body:
            with open(path, "rb") as f:
                while True:
                    chunk = f.read(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)

    def do_HEAD(self):
        self._serve_file(send_body=False)

    def do_GET(self):
        self._serve_file(send_body=True)

    def do_POST(self):
        if not self.path.startswith("/TSS/"):
            self.send_error(404)
            return
        req_body = self._read_post_body()
        target_url = f"http://gs.apple.com{self.path}"
        fwd_headers = {
            "Host": "gs.apple.com",
            "User-Agent": self.headers.get("User-Agent", "InetURL/1.0"),
            "Content-Type": self.headers.get("Content-Type", "text/xml; charset=utf-8"),
        }
        req = urllib.request.Request(target_url, data=req_body, headers=fwd_headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                resp_body = resp.read()
                _maybe_capture_tss_ticket(resp_body)
                self.send_response(resp.status)
                for hk, hv in resp.headers.items():
                    if hk.lower() in ("content-type", "cache-control", "pragma"):
                        self.send_header(hk, hv)
                self.send_header("Content-Length", str(len(resp_body)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(resp_body)
        except urllib.error.HTTPError as e:
            ebody = e.read() or b""
            self.send_response(e.code)
            self.send_header("Content-Length", str(len(ebody)))
            self.send_header("Connection", "close")
            self.end_headers()
            if ebody:
                self.wfile.write(ebody)
        except Exception as exc:
            msg = f"TSS proxy error: {exc}\n".encode("utf-8", "replace")
            self.send_response(502)
            self.send_header("Content-Length", str(len(msg)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(msg)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True, help="Directory containing device/iPhone8,1 and local_1588.ipsw")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    args = ap.parse_args()

    os.chdir(os.path.abspath(args.root))
    ThreadingHTTPServer((args.host, args.port), RangeHandler).serve_forever()

if __name__ == "__main__":
    main()
