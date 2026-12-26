#!/usr/bin/env python3
"""
Zero-dependency local HTTP server for testing Godot 4 Web (HTML5 / WebGL 2.0) exports.
Serves builds/web on http://127.0.0.1:8060 with proper MIME types and Cache-Control: no-store.
"""
from __future__ import annotations

import argparse
import functools
import http.server
import socketserver
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_WEB_DIR = ROOT_DIR / "builds" / "web"

MIME_OVERRIDES = {
    ".wasm": "application/wasm",
    ".pck": "application/octet-stream",
    ".js": "application/javascript",
    ".mjs": "application/javascript",
    ".json": "application/json",
    ".png": "image/png",
    ".ogg": "audio/ogg",
    ".mp3": "audio/mpeg",
    ".wav": "audio/wav",
    ".html": "text/html; charset=utf-8",
}


class NoCacheGodotHandler(http.server.SimpleHTTPRequestHandler):
    def guess_type(self, path: str) -> str:
        ext = Path(path).suffix.lower()
        if ext in MIME_OVERRIDES:
            return MIME_OVERRIDES[ext]
        return super().guess_type(path)

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store, must-revalidate")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        super().end_headers()


def main() -> int:
    parser = argparse.ArgumentParser(description="Serve Godot 4 Web build locally on 127.0.0.1:8060")
    parser.add_argument("--dir", type=Path, default=DEFAULT_WEB_DIR, help="Directory to serve (default: builds/web)")
    parser.add_argument("--port", type=int, default=8060, help="Port to bind (default: 8060)")
    args = parser.parse_args()

    serve_dir = args.dir.resolve()
    if not serve_dir.is_dir():
        print(f"ERROR: Web build directory does not exist: {serve_dir}")
        print("Export the Web target first: python tools/build_release.py --target web")
        return 1

    handler = functools.partial(NoCacheGodotHandler, directory=str(serve_dir))
    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.TCPServer(("127.0.0.1", args.port), handler) as httpd:
        print(f"Serving {serve_dir} at http://127.0.0.1:{args.port}/ (Ctrl+C to stop)")
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nServer stopped.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
