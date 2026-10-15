"""Loopback-only HTTP fixtures; no real book sites or source scripts are used."""
import http.server
import json
import pathlib
import subprocess
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
BUILD = ROOT / '.tmp/import-tests/direct'

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_HEAD(self):
        self.send_response(302 if self.path == '/redirect' else 200)
        if self.path == '/redirect':
            self.send_header('Location', '/ok')
        self.end_headers()

    def do_GET(self):
        if self.path in ('/host-same-origin', '/host-cross-origin'):
            self.send_response(302)
            self.send_header('Location', '/host-echo' if self.path == '/host-same-origin' else f'http://localhost:{self.server.server_port}/host-echo')
            self.end_headers()
            return
        if self.path == '/host-echo':
            self.send_response(200)
            self.end_headers()
            self.wfile.write(json.dumps({k: self.headers.get(k, '') for k in ['Host', 'X-Fixture']}).encode())
            return
        if self.path == '/connection':
            self.send_response(200)
            self.end_headers()
            self.wfile.write(json.dumps({k: self.headers.get(k, '') for k in ['Connection', 'X-Fixture']}).encode())
            return
        if self.path == '/slow':
            time.sleep(1)
        if self.path == '/cookie-set':
            self.send_response(200)
            self.send_header('Set-Cookie', 'session=fixture; Path=/; HttpOnly')
            self.end_headers()
            self.wfile.write(b'ok')
            return
        if self.path == '/headers':
            self.send_response(200)
            self.end_headers()
            self.wfile.write(json.dumps({k: self.headers.get(k, '') for k in ['X-Fixture', 'Cookie', 'Authorization']}).encode())
            return
        if self.path == '/cross-origin':
            self.send_response(302)
            self.send_header('Location', f'http://localhost:{self.server.server_port}/headers')
            self.end_headers()
            return
        if self.path == '/redirect':
            self.send_response(302)
            self.send_header('Location', '/ok')
            self.end_headers()
            return
        self.send_response(503 if self.path == '/error' else 200)
        if self.path == '/declared-large':
            self.send_header('Content-Length', str(33 * 1024 * 1024))
        self.end_headers()
        try:
            if self.path in ('/stream-large', '/declared-large'):
                for _ in range(33):
                    self.wfile.write(b'x' * 1024 * 1024)
            else:
                self.wfile.write(b'{"bookSourceUrl":"fixture","bookSourceName":"Fixture"}')
        except (BrokenPipeError, ConnectionResetError):
            pass

server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
try:
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-cache-path',
                    str(ROOT / '.tmp/import-tests/module-cache'), '-I', str(BUILD),
                    '-L', str(BUILD), '-lLegadoImport',
                    str(ROOT / 'Tests/SourceLibraryTests/LibraryTests.swift'),
                    '-Xlinker', '-rpath', '-Xlinker', str(BUILD),
                    '-o', str(BUILD / 'library-checks')], check=True)
    subprocess.run([str(BUILD / 'library-checks'), str(ROOT / '.tmp/library-tests'),
                    f'http://127.0.0.1:{server.server_port}'], check=True, timeout=90)
finally:
    server.shutdown()
    server.server_close()
