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
parser.add_argument('--signature-objects', action='store_true', help='Check Hutool/Java Signature object interoperability fixtures')
parser.add_argument('--symmetric-objects', action='store_true', help='Check Hutool/Java Cipher shared-state fixtures')
parser.add_argument('--parameters-objects', action='store_true', help='Check JDK AlgorithmParameters/Cipher fixtures')
parser.add_argument('--native-oaep', type=Path, help='Reverse-check six native OAEP ciphertexts with the actual JDK')
args = parser.parse_args()
if sum([args.signature_objects, args.symmetric_objects, args.parameters_objects]) > 1:
    parser.error('Select one object fixture family')
if args.native_oaep and any([args.signature_objects, args.symmetric_objects, args.parameters_objects]):
    parser.error('Native OAEP reciprocal checking is a separate reference family')
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/java-types-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
artifacts = [(item, output / item['file']) for item in lock.values()]
hutool = []
if args.signature_objects or args.symmetric_objects:
    for item in json.loads((root / 'Tests/ReaderTests/CryptoReference.lock.json').read_text())['artifacts']:
        if item['file'].startswith('hutool-'):
            target = root / '.tmp/crypto-reference' / item['file']
            target.parent.mkdir(parents=True, exist_ok=True)
            artifacts.append((item, target))
            hutool.append(str(target))
for item, target in artifacts:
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
family = 'Signature' if args.signature_objects else 'Symmetric' if args.symmetric_objects else 'Parameters' if args.parameters_objects else None
fixture = root / 'Tests/ReaderTests' / (family + 'ObjectCases.json' if family else 'JavaTypesReferenceCases.json')
if args.native_oaep:
    fixture = args.native_oaep
    native_cases = json.loads(fixture.read_text())
    if len(native_cases) != 6 or any(not item['id'].startswith('rsa-oaep-') or not item['id'].endswith('-parameters-roundtrip') for item in native_cases):
        raise SystemExit('Unexpected native OAEP reciprocal fixture set')
actual = output / (family.lower() + '-objects-actual.json' if family else 'actual.json')
if args.native_oaep:
    actual = output / 'native-oaep-reciprocal-actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', ':'.join([str(classes), str(jar), *hutool]),
                'JavaTypesReference', str(fixture), str(actual), *([str(root / 'Tests/ReaderTests' / (family + 'ObjectReference.js'))] if family in ['Signature', 'Symmetric'] else [])], check=True, timeout=60)
expected = [item['expected'] for item in json.loads(fixture.read_text())]
values = json.loads(actual.read_text())
if values != expected:
    raise SystemExit('Original Java type output differs; inspect ' + str(actual.relative_to(root)))
reference = 'AlgorithmParameters' if args.parameters_objects else 'Hutool 5.8.22 ' + family + ' objects' if family else 'Android 15 Base64'
if args.native_oaep:
    reference = 'native OAEP encryption / JDK decryption'
print('PASS original Rhino 1.8.1 / JDK 17 / ' + reference + ': ' + str(len(values)) + ' synthetic cases')
