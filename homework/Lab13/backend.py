#!/usr/bin/env python3
"""Lab13 的正常上游后端，监听 127.0.0.1:59999。"""
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"course backend ok\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
        ts = datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")
        print(
            f"[course-backend] {ts} client={self.client_address[0]} "
            f'request="GET {self.path}" status=200',
            flush=True,
        )

    def log_message(self, fmt, *args):
        return


if __name__ == "__main__":
    ts = datetime.now(timezone.utc).astimezone().isoformat(timespec="seconds")
    print(f"[course-backend] {ts} listening on 127.0.0.1:59999", flush=True)
    HTTPServer(("127.0.0.1", 59999), Handler).serve_forever()
