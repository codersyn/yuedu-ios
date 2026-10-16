#!/usr/bin/env python3
"""Run the pinned development oracle; never add Java to the application runtime."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', type=Path, help='Existing JDK 17 or newer; no global installation')
parser.add_argument('--download', action='store_true', help='Download checksum-pinned test jars from Maven Central')
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
output = root / '.tmp/jsonpath-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JSONPathReference.lock.json').read_text())
jars = []
for item in lock['artifacts']:
    target = output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference jar; run with --download: ' + item['file'])
        with urllib.request.urlopen(item['url'], timeout=30) as response:
            data = response.read(2 * 1024 * 1024 + 1)
        if len(data) > 2 * 1024 * 1024:
            raise SystemExit('Reference jar exceeds download bound')
        if hashlib.sha256(data).hexdigest() != item['sha256']:
            raise SystemExit('Reference download checksum mismatch: ' + item['file'])
        target.write_bytes(data)
    if hashlib.sha256(target.read_bytes()).hexdigest() != item['sha256']:
        raise SystemExit('Cached reference checksum mismatch: ' + item['file'])
    jars.append(str(target))
java = args.java_home / 'bin/java' if args.java_home else shutil.which('java')
javac = args.java_home / 'bin/javac' if args.java_home else shutil.which('javac')
if not java or not javac:
    raise SystemExit('A working JDK 17+ is required only for oracle regeneration')
classpath = ':'.join(jars)
classes = output / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(javac), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath,
                '-d', str(classes), str(root / 'Tests/ReaderTests/JSONPathReference.java')], check=True, timeout=60)
def canonical(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=False, separators=(',', ':'))
total = 0
for name, actual_name in [('JSONPathReferenceCases.json', 'actual.json'),
                          ('JSONPathDottedReferenceCases.json', 'actual-dotted.json'),
                          ('JSONPathRelativeReferenceCases.json', 'actual-relative.json')]:
    fixture = root / 'Tests/ReaderTests' / name
    actual_file = output / actual_name
    subprocess.run([str(java), '-cp', str(classes) + ':' + classpath, 'JSONPathReference',
                    str(fixture), str(actual_file)], check=True, timeout=60)
    expected = json.loads(fixture.read_text())
    actual = json.loads(actual_file.read_text())
    if canonical(expected) != canonical(actual):
        raise SystemExit('Original parser output changed; inspect ' + str(actual_file.relative_to(root)))
    total += len(actual)
print('PASS pinned original parser matches all ' + str(total) + ' committed oracle cases')
