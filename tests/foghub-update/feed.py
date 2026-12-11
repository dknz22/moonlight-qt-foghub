"""Loopback-only test feed. Change the mode file between client checks/downloads."""
import argparse
import json
import socket
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Feed(BaseHTTPRequestHandler):
    def do_GET(self):
        mode = args.mode.read_text(encoding="utf-8-sig").strip()
        directory = args.old if mode == "current" else args.new
        name = self.path.removeprefix("/")
        if name != "signed-win-x64.json" and name != next(directory.glob("*-full.nupkg")).name:
            self.send_error(404)
            return
        data = (directory / name).read_bytes()
        if name.endswith(".json") and mode == "unsigned":
            envelope = json.loads(data)
            envelope["signature"] = ""
            data = json.dumps(envelope).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        if name.endswith(".nupkg"):
            if mode == "interrupt":
                self.wfile.write(data[:len(data) // 3])
                self.connection.shutdown(socket.SHUT_RDWR)
                return
            if mode == "corrupt":
                data = data[:-1] + bytes([data[-1] ^ 1])
        for offset in range(0, len(data), 256 * 1024):
            self.wfile.write(data[offset:offset + 256 * 1024])
            if name.endswith(".nupkg"):
                time.sleep(0.01)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for argument in ("old", "new", "mode"):
        parser.add_argument(argument, type=Path)
    args = parser.parse_args()
    ThreadingHTTPServer(("127.0.0.1", 18479), Feed).serve_forever()
