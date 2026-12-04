#!/usr/bin/env python3
"""Compile the production WebKit adapter and test actual loopback resource loads."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import os
import subprocess
import threading

root = Path(__file__).resolve().parents[1]
modules_dir = root / '.tmp/reader-tests'
output = root / '.tmp/webkit-tests'
output.mkdir(parents=True, exist_ok=True)
target = os.environ.get('MACOS_TARGET') or f'{os.uname().machine}-apple-macosx13.0'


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


subprocess.run(['bash', 'scripts/build-macos-modules.sh', str(modules_dir)], cwd=root, check=True)

server = ThreadingHTTPServer(('127.0.0.1', 0), Handler)
thread = threading.Thread(target=server.serve_forever, daemon=True)
thread.start()
try:
    sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
    executable = output / 'webkit-checks'
    subprocess.run([
        'xcrun', 'swiftc', '-swift-version', '5', '-parse-as-library',
        '-target', target,
        '-module-cache-path', str(output / 'module-cache'),
        '-I', str(modules_dir), '-L', str(modules_dir),
        '-I', 'Sources/CXPath', '-Xcc', f'-I{sdk}/usr/include/libxml2',
        '-lYueduCore', '-lLegadoReader', '-lLegadoImport', '-lSwiftSoup',
        str(root / 'Tests/WebKitTests/WebKitChecks.swift'),
        '-Xlinker', '-rpath', '-Xlinker', str(modules_dir),
        '-o', str(executable),
    ], cwd=root, check=True)
    subprocess.run([str(executable), f'http://127.0.0.1:{server.server_port}'], cwd=root, check=True, timeout=60)
finally:
    server.shutdown()
    server.server_close()
