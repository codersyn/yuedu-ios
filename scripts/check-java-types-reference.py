#!/usr/bin/env python3
"""Check bounded Java class fixtures against pinned Rhino and actual AOSP Base64.

Test-only references; nothing downloaded here enters the application runtime.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/java-types-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
for item in lock.values():
    target = output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '30', '--max-filesize', '4000000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True)
    if target.stat().st_size > 4000000 or hashlib.sha256(target.read_bytes()).hexdigest() != item['sha256']:
        raise SystemExit('Reference checksum/size mismatch: ' + item['file'])
stubs = []
for name in ['android.compat.annotation.UnsupportedAppUsage', 'android.ravenwood.annotation.RavenwoodKeepWholeClass']:
    package, cls = name.rsplit('.', 1)
    path = output / (cls + '.java')
    path.write_text('package ' + package + '; public @interface ' + cls + ' {}\n')
    stubs.append(str(path))
classes = output / 'classes'
classes.mkdir(exist_ok=True)
jar = output / lock['rhino']['file']
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8',
                '-cp', str(jar), '-d', str(classes), *stubs, str(output / 'Base64.java'),
                str(root / 'Tests/ReaderTests/JavaTypesReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/JavaTypesReferenceCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + str(jar),
                'JavaTypesReference', str(fixture), str(actual)], check=True, timeout=60)
expected = [item['expected'] for item in json.loads(fixture.read_text())]
values = json.loads(actual.read_text())
if values != expected:
    raise SystemExit('Original Java type output differs; inspect .tmp/java-types-reference/actual.json')
print('PASS original Rhino 1.8.1 / JDK 17 / Android 15 Base64: ' + str(len(values)) + ' synthetic cases')
