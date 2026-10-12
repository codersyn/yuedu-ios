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
parser.add_argument('--key-objects', action='store_true', help='Check Key interface conversion, native JS objects, prototypes and getter effects')
parser.add_argument('--class-objects', action='store_true', help='Check concrete Java class call, construction, cast, instanceof and Proxy effects')
parser.add_argument('--proxy-objects', action='store_true', help='Check original Proxy construction, revocation, Key conversion and getter effects')
parser.add_argument('--brand-objects', action='store_true', help='Check original native Error/Promise Key conversion and getter effects')
parser.add_argument('--normalization-objects', action='store_true', help='Check original String.normalize conversions, metadata and errors')
parser.add_argument('--reader-wrapper', action='store_true', help='Use the fixed original reader wrappers; compare a separate frozen profile')
parser.add_argument('--native-oaep', type=Path, help='Reverse-check six native OAEP ciphertexts with the actual JDK')
args = parser.parse_args()
if sum([args.signature_objects, args.symmetric_objects, args.parameters_objects, args.key_objects, args.class_objects, args.proxy_objects, args.brand_objects, args.normalization_objects]) > 1:
    parser.error('Select one object fixture family')
if args.native_oaep and any([args.signature_objects, args.symmetric_objects, args.parameters_objects, args.key_objects, args.class_objects, args.proxy_objects, args.brand_objects, args.normalization_objects]):
    parser.error('Native OAEP reciprocal checking is a separate reference family')
if args.native_oaep and args.reader_wrapper:
    parser.error('Native OAEP reciprocal checking requires the default JDK class-argument profile')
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
wrapper_runtime = []
if args.reader_wrapper:
    subprocess.run(['python3', str(root / 'scripts/check-java-access-reference.py'),
                    '--java-home', str(args.java_home), *(['--download'] if args.download else [])], check=True, timeout=180)
    wrapper_runtime = [str(root / '.tmp/java-access-reference/classes'),
                       str(root / '.tmp/source-rate-reference/kotlin-stdlib-2.3.0.jar'),
                       str(root / '.tmp/source-rate-reference/annotations-13.0.jar')]
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8',
                '-cp', str(jar), '-d', str(classes), *stubs, str(output / 'Base64.java'),
                str(root / 'Tests/ReaderTests/JavaTypesReference.java'),
                *([str(root / 'Tests/ReaderTests/JavaTypesWrappedReference.java')] if args.reader_wrapper else [])], check=True, timeout=60)
family = 'Signature' if args.signature_objects else 'Symmetric' if args.symmetric_objects else 'Parameters' if args.parameters_objects else 'Key' if args.key_objects else 'Class' if args.class_objects else 'Proxy' if args.proxy_objects else 'Brand' if args.brand_objects else 'Normalization' if args.normalization_objects else None
fixture = root / 'Tests/ReaderTests' / (family + 'ObjectCases.json' if family else 'JavaTypesReferenceCases.json')
if args.native_oaep:
    fixture = args.native_oaep
    native_cases = json.loads(fixture.read_text())
    if len(native_cases) != 6 or any(not item['id'].startswith('rsa-oaep-') or not item['id'].endswith('-parameters-roundtrip') for item in native_cases):
        raise SystemExit('Unexpected native OAEP reciprocal fixture set')
actual = output / (family.lower() + '-objects-actual.json' if family else 'actual.json')
if args.reader_wrapper:
    actual = output / ((family.lower() + '-objects' if family else 'types') + '-reader-wrapped-actual.json')
if args.native_oaep:
    actual = output / 'native-oaep-reciprocal-actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', ':'.join([str(classes), str(jar), *wrapper_runtime, *hutool]),
                'JavaTypesWrappedReference' if args.reader_wrapper else 'JavaTypesReference', str(fixture), str(actual),
                *([str(root / 'Tests/ReaderTests' / (family + 'ObjectReference.js'))] if family in ['Signature', 'Symmetric'] else [])], check=True, timeout=60)
expected = [item['expected'] for item in json.loads(fixture.read_text())]
values = json.loads(actual.read_text())
if args.reader_wrapper:
    frozen = root / 'Tests/ReaderTests' / ((family or 'JavaTypes') + 'ReaderWrapped.json')
    if not frozen.is_file():
        raise SystemExit('Original reader outputs generated; freeze the separate profile before acceptance: ' + str(actual.relative_to(root)))
    profile = json.loads(frozen.read_text())
    rows = json.loads(fixture.read_text())
    hashes = [hashlib.sha256(row['code'].encode('utf-16-le', 'surrogatepass')).hexdigest() for row in rows]
    if ([row['id'] for row in profile] != [row['id'] for row in rows]
            or [row['codeUTF16LE_SHA256'] for row in profile] != hashes
            or [row['output'] for row in profile] != values):
        raise SystemExit('Original reader wrapped outputs differ: ' + str(actual.relative_to(root)))
    print('PASS fixed reader wrappers / Rhino / JDK: ' + str(len(values)) + ' ' + (family or 'JavaTypes') + ' inputs; no ART acceptance')
    raise SystemExit(0)
if values != expected:
    raise SystemExit('Original Java type output differs; inspect ' + str(actual.relative_to(root)))
reference = 'AlgorithmParameters' if args.parameters_objects else 'Java Key interface' if args.key_objects else 'concrete Java class objects' if args.class_objects else 'Proxy objects' if args.proxy_objects else 'native JS brand objects' if args.brand_objects else 'String normalization' if args.normalization_objects else 'Hutool 5.8.22 ' + family + ' objects' if family else 'Android 15 Base64'
if args.native_oaep:
    reference = 'native OAEP encryption / JDK decryption'
print('PASS original Rhino 1.8.1 / JDK 17 / ' + reference + ': ' + str(len(values)) + ' synthetic cases')
