#!/usr/bin/env python3
"""Execute the pinned reading ChineseUtils with the actual 0.2.16 dictionaries and Rhino."""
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
output = root / '.tmp/chinese-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/ChineseReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
deps = root / '.tmp/source-rate-reference'
artifacts = [(output, item) for item in [*lock['sources'], *lock['artifacts']]]
artifacts += [(deps, item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    target.parent.mkdir(parents=True, exist_ok=True)
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing Chinese reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Chinese reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original Chinese source Git blob mismatch: ' + item['file'])

extensions = (output / 'JsExtensions.kt').read_text()
functions = []
for method in ['s2t', 't2s']:
    start = extensions.index('    fun ' + method + '(')
    end = extensions.index('\n    }', start) + len('\n    }')
    functions.append(extensions[start:end])
host = output / 'ChineseHost.kt'
host.write_text('package io.legado.app.utils\nclass ChineseHost {\n' + '\n'.join(functions) + '\n}\n')
import zipfile
with zipfile.ZipFile(output / 'quick-transfer-core-0.2.16.jar') as jar:
    for method in ['s2t', 't2s']:
        original = output / 'fixed/transfer-core/src/main/resources/tc' / (method + '.txt')
        if original.read_text().splitlines() != jar.read('tc/' + method + '.txt').decode().splitlines():
            raise SystemExit('Actual JAR dictionary differs from pinned original')
with zipfile.ZipFile(output / 'quick-transfer-core-0.2.16-sources.jar') as jar:
    for name in jar.namelist():
        if name.endswith('.java'):
            original = output / 'fixed/transfer-core/src/main/java' / name
            if original.read_text().splitlines() != jar.read(name).decode().splitlines():
                raise SystemExit('Actual JAR source differs from pinned original')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
runtime += ':' + str(root / '.tmp/java-types-reference' / rhino['file']) + ':' + str(output / 'quick-transfer-core-0.2.16.jar')
java = args.java_home / 'bin/java'
subprocess.run([str(java), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
                '-classpath', runtime, '-d', str(classes), str(output / 'ChineseUtils.kt'), str(host), str(root / 'Tests/ReaderTests/ChineseReference.kt')], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(classes) + ':' + runtime, '-d', str(classes), str(root / 'Tests/ReaderTests/ChineseRhinoReference.java')], check=True, timeout=60)
unfrozen = False
for name, reference in [('ChineseCases.json', 'ChineseReferenceKt'), ('ChineseRhinoCases.json', 'ChineseRhinoReference')]:
    fixture = root / 'Tests/ReaderTests' / name
    actual = output / name
    arguments = [str(fixture), str(actual)]
    if name == 'ChineseCases.json': arguments += [str(output / 'fixed/transfer-core/src/main/resources/tc'), str(output / 'dictionary-digests.json')]
    subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, reference, *arguments], check=True, timeout=45)
    cases = json.loads(fixture.read_text())
    if any('expected' not in row for row in cases):
        print('Original Chinese outputs generated; freeze before native implementation: ' + name)
        unfrozen = True
        continue
    if json.loads(actual.read_text()) != [row['expected'] for row in cases]:
        raise SystemExit('Original Chinese output differs: ' + name)
    print('PASS pinned original Chinese formatter: ' + str(len(cases)) + ' cases in ' + name)
if unfrozen:
    raise SystemExit('Original Chinese outputs must be frozen before acceptance')

digests = json.loads((output / 'dictionary-digests.json').read_text())
if 'dictionaryDigests' not in lock:
    raise SystemExit('Freeze original exhaustive dictionary outputs before native acceptance')
if digests != lock['dictionaryDigests']:
    raise SystemExit('Original exhaustive dictionary outputs differ')
print('PASS pinned original outputs for all s2t/t2s dictionary keys')
