#!/usr/bin/env python3
"""Check the pinned BookHelp methods and AppPattern using existing JVM fixtures."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
parser.add_argument('--android-reference-root', type=Path,
                    help='Existing JNI reference from check-string-regex-android-reference.py; not ART')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
out = root / '.tmp/book-metadata-reference'
out.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/BookMetadataReference.lock.json').read_text())
dependency = root / 'Tests/ReaderTests/SourceRateReference.lock.json'
if hashlib.sha256(dependency.read_bytes()).hexdigest() != lock['dependenciesLockSHA256']:
    raise SystemExit('Pinned compiler dependency lock changed')
rate = json.loads(dependency.read_text())
deps = root / '.tmp/source-rate-reference'
artifacts = [(out, lock['source']), (root / '.tmp/script-segments-reference', lock['patterns'])]
artifacts += [(deps, item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
for folder, item in artifacts:
    target = folder / item['file']
    folder.mkdir(parents=True, exist_ok=True)
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original source blob mismatch: ' + item['file'])
fixture = root / 'Tests/ReaderTests/BookMetadataReferenceCases.json'
cases = json.loads(fixture.read_text())
inputs = [[case['kind'], case['input']] for case in cases]
if hashlib.sha256(json.dumps(inputs, ensure_ascii=False, separators=(',', ':')).encode()).hexdigest() != lock['inputsSHA256']:
    raise SystemExit('Frozen metadata inputs changed')
source = (out / lock['source']['file']).read_text()
methods = []
for name in ['Name', 'Author']:
    matches = re.findall(r'^    fun formatBook' + name + r'\([^\n]*\{[\s\S]*?^    \}', source, re.MULTILINE)
    if len(matches) != 1:
        raise SystemExit('Original formatter method is ambiguous')
    methods.append(matches[0])
original = out / 'BookMetadataOriginal.kt'
original.write_text('import io.legado.app.constant.AppPattern\nobject BookMetadataOriginal {\n' + '\n'.join(methods) + '\n}\n')
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
classes = out / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler',
                '-no-stdlib', '-no-reflect', '-jvm-target', '17', '-classpath', runtime, '-d', str(classes),
                str(root / '.tmp/script-segments-reference' / lock['patterns']['file']), str(original),
                str(root / 'Tests/ReaderTests/BookMetadataReference.kt')], check=True, timeout=60)
actual = out / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + runtime,
                'BookMetadataReferenceKt', str(fixture), str(actual)], check=True, timeout=30)
if any('expected' not in item for item in cases):
    raise SystemExit('Original metadata outputs generated; freeze and review expected values first')
if json.loads(actual.read_text()) != [case['expected'] for case in cases]:
    raise SystemExit('Pinned metadata output differs; inspect .tmp/book-metadata-reference/actual.json')
print('PASS pinned original BookHelp/AppPattern: ' + str(len(cases)) + ' metadata inputs (JVM only)')
if args.android_reference_root:
    reference = args.android_reference_root.resolve()
    java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
    jar = root / '.tmp/java-types-reference' / java_lock['rhino']['file']
    library = reference / 'liboriginalregex.dylib'
    if not jar.is_file() or not library.is_file():
        raise SystemExit('Missing existing original AOSP JNI/Rhino reference')
    if hashlib.sha256(jar.read_bytes()).hexdigest() != java_lock['rhino']['sha256']:
        raise SystemExit('Pinned Rhino checksum mismatch')
    pattern_source = (root / '.tmp/script-segments-reference' / lock['patterns']['file']).read_text()
    patterns = {}
    for kind in ['name', 'author']:
        match = re.search(r'val ' + kind + r'Regex = Regex\(("[^\n]*")\)', pattern_source)
        if not match:
            raise SystemExit('Original metadata pattern not found')
        patterns[kind] = json.loads(match[1])
    inputs = []
    for index, case in enumerate(cases):
        code = 'String(new java.lang.String(' + json.dumps(case['input'], ensure_ascii=False)
        code += ').replaceAll(' + json.dumps(patterns[case['kind']]) + ', "").trim())'
        inputs.append(dict(id=case['kind'] + '-' + str(index), code=code))
    android_inputs = out / 'android-inputs.json'
    android_inputs.write_text(json.dumps(inputs, ensure_ascii=False))
    android_classes = out / 'android-classes'
    android_classes.mkdir(exist_ok=True)
    dependencies = str(reference / 'classes') + ':' + str(jar)
    subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8',
                    '-cp', dependencies, '-d', str(android_classes),
                    str(root / 'Tests/ReaderTests/StringRegexAndroidReference.java')], check=True, timeout=60)
    android_output = out / 'android.json'
    subprocess.run([str(args.java_home / 'bin/java'), '-Xcheck:jni', '-cp', str(android_classes) + ':' + dependencies,
                    'StringRegexAndroidReference', str(android_inputs), str(android_output), '--android', str(library)],
                   check=True, timeout=30)
    if json.loads(android_output.read_text()) != [case['androidExpected'] for case in cases]:
        raise SystemExit('Original Android metadata output differs')
    print('PASS existing original AOSP Pattern/JNI: ' + str(len(cases)) + ' metadata inputs (storage bindings, not ART)')
