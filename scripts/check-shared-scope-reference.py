#!/usr/bin/env python3
"""Check original Rhino bindings/prototype/sealing on synthetic library rules.

This isolates scope behavior; it does not run Android cache/network/UI services.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--java-home', type=Path, required=True)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/shared-scope-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/SharedScopeReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
deps = root / '.tmp/source-rate-reference'
artifacts = [(output, e) for e in lock['sources']]
artifacts += [(deps, e) for e in rate['artifacts']]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing shared-scope reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https',
            '--proto-redir', '=https', '--max-time', '60', '--max-filesize', '60000000',
            '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Shared-scope reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original scope Git blob mismatch: ' + item['file'])

# Only the original getRuntimeScope method is compiled into this isolated harness.
# Its body and whole ScriptBindings/extension sources remain unchanged.
source = (output / 'RhinoScriptEngine.kt').read_text()
start = source.index('    override fun getRuntimeScope(bindings: ScriptBindings): Scriptable {')
opening = source.index('{', start)
end = opening + 1
depth = 1
while depth:
    depth += (source[end] == '{') - (source[end] == '}')
    end += 1
method = source[start:end].replace('override fun', 'fun', 1)
license_end = source.index('package com.script.rhino')
engine = output / 'OriginalScopeEngine.kt'
engine.write_text(source[:license_end] + 'import org.mozilla.javascript.Context\n'
    + 'import org.mozilla.javascript.Scriptable\nimport com.script.ScriptBindings\n'
    + 'object OriginalScopeEngine {\n' + method + '\n}\n')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(deps / e['file']) for e in rate['artifacts']
    if e['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join([str(deps / 'kotlin-stdlib-2.3.0.jar'), str(deps / 'annotations-13.0.jar'),
    str(root / '.tmp/java-types-reference' / rhino['file'])])
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler,
    'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
    '-classpath', runtime, '-d', str(classes), str(output / 'ScriptBindings.kt'),
    str(output / 'ScriptBindingsExtensions.kt'), str(engine)], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-encoding', 'UTF-8',
    '-cp', str(classes)+':'+runtime, '-d', str(classes),
    str(root / 'Tests/ReaderTests/SharedScopeReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/SharedScopeReferenceCases.json'
cases = json.loads(fixture.read_text())
if len({row['id'] for row in cases}) != len(cases):
    raise SystemExit('Duplicate shared-scope fixture ID')
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx128m', '-cp', str(classes)+':'+runtime,
    'SharedScopeReference', str(fixture), str(actual)], check=True, timeout=30)
values = json.loads(actual.read_text())
if any('expected' not in row for row in cases):
    raise SystemExit('Original shared-scope outputs generated; freeze before native implementation: '+str(actual))
if values != [row['expected'] for row in cases]:
    raise SystemExit('Original shared-scope outputs differ: '+str(actual))
print('PASS original ScriptBindings / getRuntimeScope / Rhino 1.8.1 sealing: '
    +str(len(cases))+' fixtures, '+str(sum(len(r['rules']) for r in cases))+' rule calls')
