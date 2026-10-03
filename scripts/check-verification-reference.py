#!/usr/bin/env python3
"""Recheck the pinned Kotlin verification-result expression, not Android UI."""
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
output = root / '.tmp/verification-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/VerificationReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
artifacts = [(output, lock['source'])] + [(root / '.tmp/source-rate-reference', item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
for directory, item in artifacts:
    target = directory / item['file']
    directory.mkdir(parents=True, exist_ok=True)
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original verification source blob mismatch')

source = (output / lock['source']['file']).read_text()
start = source.index('return getResult(source.getKey())!!.let {')
end = source.index('\n    }', start)
expression = source[start:end].replace('return getResult(source.getKey())!!.let {', 'return value.let {', 1)
reference = output / 'OriginalCode.kt'
reference.write_text('class NoStackTraceException(message: String): RuntimeException(message)\nfun originalCode(value: String): String {\n' + expression + '\n}\n')
deps = root / '.tmp/source-rate-reference'
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
classes = output / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                '-no-stdlib', '-no-reflect', '-jvm-target', '17', '-classpath', runtime, '-d', str(classes),
                str(reference), str(root / 'Tests/ReaderTests/VerificationReference.kt')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/VerificationCodeCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + runtime, 'VerificationReferenceKt',
                str(fixture), str(actual)], check=True, timeout=30)
cases = json.loads(fixture.read_text())
if any('expected' not in case for case in cases):
    raise SystemExit('Reference results generated; frozen expected outputs are required before acceptance')
if json.loads(actual.read_text()) != [case['expected'] for case in cases]:
    raise SystemExit('Original verification result differs; inspect ' + str(actual.relative_to(root)))
print('PASS pinned original Kotlin verification text: ' + str(len(cases)) + ' synthetic inputs')
