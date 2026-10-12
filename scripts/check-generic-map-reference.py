#!/usr/bin/env python3
"""Verify Map fixtures with the fixed reader wrappers and original Kotlin String adapter."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', type=Path, required=True)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/generic-map-reference'
output.mkdir(parents=True, exist_ok=True)
fixtures = root / 'Tests/ReaderTests'
lock = json.loads((fixtures / 'GenericMapReference.lock.json').read_text())
for item in lock['sources']:
    target = output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned Map source: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '30', '--max-filesize', '100000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True, timeout=35)
    data = target.read_bytes()
    if len(data) > 100000 or hashlib.sha256(data).hexdigest() != item['sha256'] or hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Pinned Map source mismatch: ' + item['file'])

def checked(command, name):
    with (output / (name + '.log')).open('w') as log:
        result = subprocess.run(command, cwd=root, stdout=log, stderr=subprocess.STDOUT, timeout=240)
    if result.returncode:
        raise SystemExit('Reference failed: ' + name + '; inspect ' + str(output / (name + '.log')))

suffix = ['--java-home', str(args.java_home), *(['--download'] if args.download else [])]
checked(['python3', str(root / 'scripts/check-java-access-reference.py'), *suffix], 'original-wrappers')
checked(['python3', str(root / 'scripts/check-source-rate-reference.py'), '--string-fields', *suffix], 'original-string-adapter')
rate = root / '.tmp/source-rate-reference'
rhino = root / '.tmp/java-types-reference/rhino-1.8.1.jar'
rate_lock = json.loads((fixtures / lock['stringAdapterLock']).read_text())
for item in [rate_lock['stringFields']['artifact'], rate_lock['rhino']]:
    data = (rate / item['file']).read_bytes()
    if hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Reference artifact checksum mismatch')
rhino_lock = json.loads((fixtures / 'JavaTypesReference.lock.json').read_text())['rhino']
if hashlib.sha256(rhino.read_bytes()).hexdigest() != rhino_lock['sha256']:
    raise SystemExit('Map Rhino checksum mismatch')
classpath = ':'.join(map(str, [output, rhino, rate / 'gson-2.13.2.jar', rate / 'classes',
                              root / '.tmp/java-access-reference/classes', rate / 'kotlin-stdlib-2.3.0.jar', rate / 'annotations-13.0.jar']))
checked([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath, '-d', str(output),
         str(fixtures / 'GenericMapReference.java'), str(fixtures / 'StringMapReference.java')], 'compile')
for family, runner, count, field, directory in [
    ('GenericMap', 'GenericMapReference', 82, 'code', fixtures),
    ('StringMap', 'StringMapReference', 125, 'text', fixtures),
    ('HeaderScalar', 'StringMapReference', 4, 'text', root / 'Tests/SourceLibraryTests'),
]:
    source = directory / (family + 'Cases.json')
    rows = json.loads(source.read_text())
    profiles = json.loads((directory / (family + 'ReaderWrapped.json')).read_text())
    if len(rows) != count or len(profiles) != count or len({row['id'] for row in rows}) != count:
        raise SystemExit('Map reference coverage or identities changed')
    for row, profile in zip(rows, profiles):
        if row['id'] != profile['id'] or hashlib.sha256(row[field].encode('utf-16le')).hexdigest() != profile[field + 'UTF16LE_SHA256']:
            raise SystemExit('Original Map source input differs')
    actual = output / (family + '-actual.json')
    checked([str(args.java_home / 'bin/java'), '-cp', classpath, runner, str(source), str(actual)], family)
    if json.loads(actual.read_text()) != [profile['output'] for profile in profiles]:
        raise SystemExit('Original Map output differs; inspect ' + str(actual))
    print('PASS original ' + family + ': ' + str(count) + ' fixed inputs and UTF-16 digests')
