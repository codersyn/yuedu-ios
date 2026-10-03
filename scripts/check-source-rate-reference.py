#!/usr/bin/env python3
"""Recheck synthetic actions with the pinned original Kotlin rate limiter.

Only the seven clock reads are replaced. Minimal source/record/exception types
provide the Android-independent test environment; no reference code enters iOS.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
parser.add_argument('--string-fields', action='store_true', help='Check the original Gson String field adapter')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/source-rate-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
artifacts = [lock['source'], *lock['artifacts'], lock['rhino']]
if args.string_fields:
    artifacts += [lock['stringFields']['source'], lock['stringFields']['artifact']]
for item in artifacts:
    target = output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned rate reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Pinned rate reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original rate reference blob mismatch')

source = (output / lock['source']['file']).read_text()
if source.count('System.currentTimeMillis()') != 7:
    raise SystemExit('Original clock seam changed')
stubs = {
    'ConcurrentRateLimiter.kt': source.replace('System.currentTimeMillis()', 'ReferenceClock.now()'),
    'BaseSource.kt': 'package io.legado.app.data.entities\ninterface BaseSource { var concurrentRate: String?; fun getKey(): String }\n',
    'AnalyzeUrl.kt': 'package io.legado.app.model.analyzeRule\nclass AnalyzeUrl { data class ConcurrentRecord(val isConcurrent: Boolean, var time: Long, var frequency: Int) }\n',
    'ConcurrentException.kt': 'package io.legado.app.exception\nclass ConcurrentException(message: String, val waitTime: Int): RuntimeException(message)\n',
    'ReferenceClock.kt': 'package io.legado.app.help\nobject ReferenceClock { @JvmStatic var now: Long = 0; @JvmStatic fun now(): Long = now }\n'
}
sources = output / 'src'
sources.mkdir(exist_ok=True)
for name, text in stubs.items():
    (sources / name).write_text(text)
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(output / x['file']) for x in lock['artifacts'] if x['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(output / name) for name in ['kotlin-stdlib-2.3.0.jar', 'kotlinx-coroutines-core-jvm-1.10.2.jar', 'annotations-13.0.jar'])
if args.string_fields:
    original = (output / lock['stringFields']['source']['file']).read_text()
    start = original.index('class StringJsonDeserializer')
    end = original.index('\n/**', start)
    original = 'package io.legado.app.utils\nimport com.google.gson.*\nimport java.lang.reflect.Type\n' + original[start:end] + '\n'
    (sources / 'StringJsonDeserializer.kt').write_text(original)
    runtime += ':' + str(output / lock['stringFields']['artifact']['file'])
    subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                    '-no-stdlib', '-no-reflect', '-jvm-target', '17', '-classpath', runtime, '-d', str(classes),
                    str(sources / 'StringJsonDeserializer.kt')], check=True, timeout=60)
    classpath = str(classes) + ':' + runtime
    subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath,
                    '-d', str(classes), str(root / 'Tests/ReaderTests/SourceRateScalarReference.java')], check=True, timeout=30)
    fixture = root / 'Tests/ReaderTests/SourceRateScalarCases.json'
    actual = output / 'actual-string-fields.json'
    subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'SourceRateScalarReference', str(fixture), str(actual)], check=True, timeout=30)
    if json.loads(actual.read_text()) != [case['expected'] for case in json.loads(fixture.read_text())]:
        raise SystemExit('Original Gson field output differs; inspect ' + str(actual.relative_to(root)))
    print('PASS original StringJsonDeserializer / Gson 2.13.2: ' + str(len(json.loads(fixture.read_text()))) + ' synthetic fields')
    raise SystemExit(0)
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                '-no-stdlib', '-no-reflect', '-jvm-target', '17', '-classpath', runtime, '-d', str(classes),
                *[str(sources / name) for name in stubs], str(root / 'Tests/ReaderTests/SourceRateReference.kt')], check=True, timeout=60)
classpath = ':'.join([str(classes), runtime, str(output / lock['rhino']['file'])])
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath,
                '-d', str(classes), str(root / 'Tests/ReaderTests/SourceRateReference.java')], check=True, timeout=30)
fixture = root / 'Tests/ReaderTests/SourceRateReferenceCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'SourceRateReference', str(fixture), str(actual)], check=True, timeout=30)
cases = json.loads(fixture.read_text())
if json.loads(actual.read_text()) != [case['expected'] for case in cases]:
    raise SystemExit('Original Kotlin rate output differs; inspect ' + str(actual.relative_to(root)))
print('PASS original Kotlin 2.3.0 / coroutines 1.10.2 rate limiter: ' + str(len(cases)) + ' scenarios / ' + str(sum(len(case['actions']) for case in cases)) + ' actions')
