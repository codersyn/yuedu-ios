#!/usr/bin/env python3
"""Execute pinned original chapter helpers before comparing committed outputs."""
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
output = root / '.tmp/chapter-number-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/ChapterNumberReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
artifacts = [(output, item) for item in lock['sources']]
deps = root / '.tmp/source-rate-reference'
artifacts += [(deps, item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing chapter reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Chapter reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original chapter source Git blob mismatch: ' + item['file'])


def block(source, marker):
    start = source.index(marker)
    opening = source.index('{', start)
    level = 1
    end = opening + 1
    while level:
        level += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


strings = (output / 'StringUtils.kt').read_text()
pattern = next(line for line in (output / 'AppPattern.kt').read_text().splitlines() if 'val titleNumPattern:' in line)
extensions = (output / 'JsExtensions.kt').read_text()
helpers = output / 'OriginalChapterNumber.kt'
helpers.write_text('import java.util.regex.Pattern\nobject AppPattern {\n' + pattern + '\n}\nobject StringUtils {\nprivate var ChnMap = chnMap\n'
                   + '\n'.join(block(strings, marker) for marker in ['    private val chnMap:', '    fun fullToHalf(', '    fun chineseNumToInt(', '    fun stringToInt('])
                   + '\n}\nclass ChapterNumberHost {\n' + block(extensions, '    fun toNumChapter(') + '\n}\n')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
runtime += ':' + str(root / '.tmp/java-types-reference' / rhino['file'])
java = args.java_home / 'bin/java'
subprocess.run([str(java), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
                '-classpath', runtime, '-d', str(classes), str(helpers), str(root / 'Tests/ReaderTests/ChapterNumberReference.kt')], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(classes) + ':' + runtime, '-d', str(classes),
                str(root / 'Tests/ReaderTests/ChapterNumberRhinoReference.java')], check=True, timeout=60)
unfrozen = False
for fixture_name, reference in [('ChapterNumberCases.json', 'ChapterNumberReferenceKt'), ('ChapterNumberRhinoCases.json', 'ChapterNumberRhinoReference')]:
    fixture = root / 'Tests/ReaderTests' / fixture_name
    actual = output / fixture_name
    extra = [str(output / 'decimal-digits.txt')] if reference == 'ChapterNumberRhinoReference' else []
    subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, reference, str(fixture), str(actual), *extra], check=True, timeout=30)
    cases = json.loads(fixture.read_text())
    if any('expected' not in row for row in cases):
        print('Original outputs generated; freeze before native implementation: ' + fixture_name)
        unfrozen = True
        continue
    if json.loads(actual.read_text()) != [row['expected'] for row in cases]:
        raise SystemExit('Original chapter outputs differ: ' + fixture_name)
    print('PASS pinned original chapter reference: ' + str(len(cases)) + ' cases in ' + fixture_name)
if unfrozen:
    raise SystemExit('Original chapter outputs must be frozen before acceptance')
if hashlib.sha256((output / 'decimal-digits.txt').read_bytes()).hexdigest() != lock['decimalDigitDigest']:
    raise SystemExit('Original exhaustive Java digit table differs')
