#!/usr/bin/env python3
"""Compile the production WebKit adapter and test actual loopback resource loads."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import threading

root = Path(__file__).resolve().parents[1]
output = root / '.tmp/webkit-tests'
output.mkdir(parents=True, exist_ok=True)
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        pages = {
            '/page': "<script src='/asset.js'></script><script>fetch('/fetch.bin')</script>",
            '/framepage': "<iframe src='/frame'></iframe>",
            '/frame': "<script src='/frameasset.js'></script>",
            '/link': "<a href='/never-requested.bin'>Link only</a><script>performance.mark('/never-requested.bin')</script>",
            '/empty': "<p>Empty page</p>",
        }
        html = self.path in pages
        data = ('<!doctype html><html><body>' + pages[self.path] + '</body></html>').encode() if html else b'void 0;'
        self.send_response(200)
        self.send_header('Content-Type', 'text/html; charset=utf-8' if html else 'application/javascript')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *args):
        pass
server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    sources = sorted((root / 'Sources/LegadoImport').glob('*.swift'))
    sources += [root / 'Sources/LegadoReader' / (name + '.swift') for name in
                ['ReaderError', 'ReaderPage', 'ReaderWebOptions', 'ReaderResourceScript', 'ReaderInteraction', 'ReaderVerification', 'ScriptCookies']]
    sources += [root / 'App/AutomaticBrowser.swift', root / 'Tests/WebKitTests/WebKitChecks.swift']
    executable = output / 'webkit-checks'
    subprocess.run(['xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library', '-module-cache-path', str(output / 'module-cache'),
                    *map(str, sources), '-o', str(executable)], cwd=root, check=True)
    subprocess.run([str(executable), f'http://127.0.0.1:{server.server_port}'], cwd=root, check=True, timeout=60)
finally:
    server.shutdown()
    server.server_close()
