#!/usr/bin/env python3
"""Execute the pinned JsURL and exact JsExtensions toURL overloads with JDK/Rhino."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
parser.add_argument('--reader-wrapper', action='store_true', help='Use the fixed reader ClassShutter/WrapFactory on JDK URL objects')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/url-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/URLReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
deps = root / '.tmp/source-rate-reference'
artifacts = [(output, item) for item in lock['sources']]
artifacts += [(deps, item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing URL reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('URL reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original URL source Git blob mismatch: ' + item['file'])

extensions = (output / 'JsExtensions.kt').read_text()
start = extensions.index('    fun toURL(')
end = extensions.index('\n    }', extensions.index('    fun toURL(', start + 1)) + len('\n    }')
host = output / 'URLHost.kt'
host.write_text('package io.legado.app.utils\nclass URLHost {\n' + extensions[start:end] + '\n}\n')
keep = output / 'Keep.kt'
keep.write_text('package androidx.annotation\nannotation class Keep\n')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
runtime += ':' + str(root / '.tmp/java-types-reference' / rhino['file'])
if args.reader_wrapper:
    subprocess.run(['python3', str(root / 'scripts/check-java-access-reference.py'),
                    '--java-home', str(args.java_home), *(['--download'] if args.download else [])], check=True, timeout=180)
    runtime += ':' + str(root / '.tmp/java-access-reference/classes')
java = args.java_home / 'bin/java'
subprocess.run([str(java), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
                '-classpath', runtime, '-d', str(classes), str(output / 'JsURL.kt'), str(keep), str(host), str(root / 'Tests/ReaderTests/URLReference.kt')], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(classes) + ':' + runtime, '-d', str(classes), str(root / 'Tests/ReaderTests/URLRhinoReference.java')], check=True, timeout=60)
unfrozen = False
for name, reference in [('URLCases.json', 'URLReferenceKt'), ('URLRhinoCases.json', 'URLRhinoReference')]:
    fixture = root / 'Tests/ReaderTests' / name
    wrapped = args.reader_wrapper and reference == 'URLRhinoReference'
    actual = output / ('URLRhinoReaderActual.json' if wrapped else name)
    subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, reference, str(fixture), str(actual),
                    *(['reader-wrapper'] if wrapped else [])], check=True, timeout=30)
    cases = json.loads(fixture.read_text())
    if any('expected' not in row for row in cases):
        print('Original URL outputs generated; freeze before native implementation: ' + name)
        unfrozen = True
        continue
    if json.loads(actual.read_text()) != [row.get('readerExpected', row['expected']) if wrapped else row['expected'] for row in cases]:
        raise SystemExit('Original URL output differs: ' + name)
    print('PASS pinned original URL formatter' + (' with actual reader wrapper (JDK only)' if wrapped else '')
          + ': ' + str(len(cases)) + ' cases in ' + name)
if unfrozen:
    raise SystemExit('Original URL outputs must be frozen before acceptance')
