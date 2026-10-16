#!/usr/bin/env python3
"""Run the pinned reader's JS_PATTERN; no source scripts or websites execute."""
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
out = root / '.tmp/script-segments-reference'
out.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/ScriptSegmentsReference.lock.json').read_text())
rate_path = root / 'Tests/ReaderTests/SourceRateReference.lock.json'
if hashlib.sha256(rate_path.read_bytes()).hexdigest() != lock['dependenciesLockSHA256']:
    raise SystemExit('Pinned compiler dependency lock changed')
rate = json.loads(rate_path.read_text())
deps = root / '.tmp/source-rate-reference'
artifacts = [(out, lock['source'])] + [(deps, a) for a in [*rate['artifacts'], rate['stringFields']['artifact']]]
for folder, item in artifacts:
    target = folder / item['file']
    folder.mkdir(parents=True, exist_ok=True)
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'],
                        '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original pattern source blob mismatch')
fixture = root / 'Tests/ReaderTests/ScriptSegmentsCases.json'
cases = json.loads(fixture.read_text())
inputs = [[case['name'], case['input']] for case in cases]
if hashlib.sha256(json.dumps(inputs, ensure_ascii=False, separators=(',', ':')).encode()).hexdigest() != lock['inputsSHA256']:
    raise SystemExit('Frozen segmentation inputs changed')
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
classes = out / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                '-no-stdlib', '-no-reflect', '-jvm-target', '17', '-classpath', runtime, '-d', str(classes),
                str(out / lock['source']['file']), str(root / 'Tests/ReaderTests/ScriptSegmentsReference.kt')], check=True, timeout=60)
actual = out / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + runtime, 'ScriptSegmentsReferenceKt',
                str(fixture), str(actual)], check=True, timeout=30)
if any('expected' not in case for case in cases):
    raise SystemExit('Original results generated; freeze and review expected segmentation first')
if json.loads(actual.read_text()) != [case['expected'] for case in cases]:
    raise SystemExit('Pinned original segmentation differs; inspect ' + str(actual.relative_to(root)))
print('PASS pinned original JS_PATTERN: ' + str(len(cases)) + ' inputs (JVM segmentation only)')
