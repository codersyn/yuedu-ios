#!/usr/bin/env python3
"""Verify fixed original normalize sources and independent Rhino profiles."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
directory = root / 'Tests/ReaderTests'
lock = json.loads((directory / 'NormalizationReference.lock.json').read_text())
item = lock['data']
data = (directory / item['file']).read_bytes()
if len(data) != item['size'] or hashlib.sha256(data).hexdigest() != item['sha256']:
    raise SystemExit('Official normalization data checksum/size mismatch')
output = root / '.tmp/string-normalization-reference'
output.mkdir(parents=True, exist_ok=True)
for item in lock['sources']:
    target = output / item['file']
    if not target.exists():
        if not args.download:
            raise SystemExit('Missing pinned normalize source: ' + item['file'])
        downloaded = output / (item['file'] + '.download')
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '30', '--max-filesize', '1000000', '--silent', '--show-error',
                        item['url'], '--output', str(downloaded)], check=True, timeout=35)
        source = downloaded.read_bytes()
        if item['url'].endswith('?format=TEXT'):
            source = base64.b64decode(source, validate=True)
        if hashlib.sha256(source).hexdigest() != item['sha256']:
            raise SystemExit('Downloaded normalize source checksum mismatch')
        target.write_bytes(source)
    source = target.read_bytes()
    blob = hashlib.sha1(b'blob ' + str(len(source)).encode() + b'\0' + source).hexdigest()
    if len(source) > 1000000 or hashlib.sha256(source).hexdigest() != item['sha256'] or blob != item['gitBlob']:
        raise SystemExit('Pinned normalize source checksum/blob mismatch: ' + item['file'])
print('PASS original Rhino/AOSP normalize sources and Unicode data lock; no ART acceptance')
for wrapped in [False, True]:
    subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'),
                    '--java-home', str(args.java_home), '--normalization-objects',
                    *(['--reader-wrapper'] if wrapped else []), *(['--download'] if args.download else [])],
                   check=True, timeout=180)
