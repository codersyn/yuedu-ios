#!/usr/bin/env python3
"""Run pinned original QueryTTF/replaceFont on synthetic inputs; no Android/UI claims."""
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
output = root / '.tmp/font-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/FontReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
artifacts = [(output, item) for item in lock['sources']]
artifacts += [(root / '.tmp/source-rate-reference', item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned font reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Font reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original font source Git blob mismatch: ' + item['file'])

source = output / 'src/io/legado/app/model/analyzeRule/QueryTTF.java'
source.parent.mkdir(parents=True, exist_ok=True)
source.write_text((output / 'QueryTTF.java').read_text().replace('import androidx.annotation.Keep;\n', '').replace('@Keep\n', ''))
extensions = (output / 'JsExtensions.kt').read_text()
start = extensions.index('    fun replaceFont(\n')
end = extensions.index('\n    /**', start)
replacement = extensions[start:end].replace('fun replaceFont(', 'fun originalReplaceFont(', 1)
strings = (output / 'StringExtensions.kt').read_text()
start = strings.index('fun CharSequence.toStringArray()')
end = strings.index('\nfun String.escapeRegex', start)
helpers = output / 'OriginalFont.kt'
helpers.write_text('import io.legado.app.model.analyzeRule.QueryTTF\nimport java.lang.Character.codePointCount\nimport java.lang.Character.offsetByCodePoints\n' + strings[start:end] + '\n' + replacement + '\n')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
deps = root / '.tmp/source-rate-reference'
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
runtime += ':' + str(root / '.tmp/java-types-reference' / rhino['file'])
java = args.java_home / 'bin/java'
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', runtime, '-d', str(classes), str(source), str(root / 'Tests/ReaderTests/FontReference.java')], check=True, timeout=60)
subprocess.run([str(java), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
                '-classpath', str(classes) + ':' + runtime, '-d', str(classes), str(helpers), str(root / 'Tests/ReaderTests/FontReplaceReference.kt')], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(classes) + ':' + runtime, '-d', str(classes), str(root / 'Tests/ReaderTests/FontRhinoReference.java')], check=True, timeout=60)
font_fixture = root / 'Tests/ReaderTests/FontCases.json'
replace_fixture = root / 'Tests/ReaderTests/FontReplaceCases.json'
actual = output / 'actual.json'
scales = output / 'scales.json'
replaced = output / 'replaced.json'
subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, 'FontReference', str(font_fixture), str(actual), str(scales)], check=True, timeout=30)
subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, 'FontReplaceReferenceKt', str(font_fixture), str(replace_fixture), str(replaced)], check=True, timeout=30)
rhino_fixture = root / 'Tests/ReaderTests/FontRhinoCases.json'
rhino_actual = output / 'rhino.json'
subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, 'FontRhinoReference', str(font_fixture), str(rhino_fixture), str(rhino_actual)], check=True, timeout=30)
rhino_cases = json.loads(rhino_fixture.read_text())
fonts = json.loads(font_fixture.read_text())
replacements = json.loads(replace_fixture.read_text())
if any('expected' not in item for item in fonts + replacements + rhino_cases):
    raise SystemExit('Original font outputs generated; freeze expected results before native implementation/acceptance')
if json.loads(actual.read_text()) != [item['expected'] for item in fonts] or json.loads(replaced.read_text()) != [item['expected'] for item in replacements]:
    raise SystemExit('Original font/replaceFont results differ; inspect .tmp/font-reference')
if json.loads(rhino_actual.read_text()) != [item['expected'] for item in rhino_cases]:
    raise SystemExit('Original Rhino font behavior differs; inspect .tmp/font-reference/rhino.json')
scale_digest = hashlib.sha256(('\n'.join(json.loads(scales.read_text()))+'\n').encode()).hexdigest()
if scale_digest != lock['scaleDigest']:
    raise SystemExit('Original exhaustive float spelling differs')
print('PASS pinned original QueryTTF: ' + str(len(fonts)) + ' synthetic fonts, ' + str(len(replacements)) + ' replacements and all 65536 scale spellings')
