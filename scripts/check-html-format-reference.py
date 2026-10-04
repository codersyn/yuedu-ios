#!/usr/bin/env python3
"""Execute the pinned HtmlFormatter, with its measured null-base URL helper only."""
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
output = root / '.tmp/html-format-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/HTMLFormatReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
deps = root / '.tmp/source-rate-reference'
artifacts = [(output, item) for item in lock['sources']]
artifacts += [(deps, item) for item in [*rate['artifacts'], rate['stringFields']['artifact']]]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, item in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    target = directory / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing HTML reference: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '60', '--max-filesize', '60000000', '--silent', '--show-error', item['url'], '--output', str(target)], check=True, timeout=65)
    data = target.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('HTML reference checksum mismatch: ' + item['file'])
    if item.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Original HTML source Git blob mismatch: ' + item['file'])

network = (output / 'NetworkUtils.kt').read_text()
start = network.index('        val relativePathTrim = relativePath.trim()', network.index('fun getAbsoluteURL(baseURL: URL?'))
end = network.index('\n', network.index('        if (baseURL == null) return relativePathTrim', start))
helper = output / 'NetworkNullBase.kt'
helper.write_text('package io.legado.app.utils\nimport java.net.URL\nobject NetworkUtils {\nfun getAbsoluteURL(baseURL: URL?, relativePath: String): String {\n'
                  + network[start:end] + '\nerror("Only the original null-base branch is measured here")\n}\n}\n')
analyze = (output / 'AnalyzeUrl.kt').read_text()
pattern = next(line for line in analyze.splitlines() if 'val paramPattern:' in line)
url = output / 'URLPattern.kt'
url.write_text('package io.legado.app.model.analyzeRule\nimport java.util.regex.Pattern\nclass AnalyzeUrl { companion object {\n' + pattern + '\n} }\n')
extensions = (output / 'JsExtensions.kt').read_text()
start = extensions.index('    fun htmlFormat(')
end = extensions.index('\n    }', start) + len('\n    }')
host = output / 'HTMLFormatHost.kt'
host.write_text('package io.legado.app.utils\nclass HTMLFormatHost {\n' + extensions[start:end] + '\n}\n')
classes = output / 'classes'
classes.mkdir(exist_ok=True)
compiler = ':'.join(str(deps / item['file']) for item in rate['artifacts'] if item['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime = ':'.join(str(deps / name) for name in ['kotlin-stdlib-2.3.0.jar', 'annotations-13.0.jar', rate['stringFields']['artifact']['file']])
runtime += ':' + str(root / '.tmp/java-types-reference' / rhino['file'])
java = args.java_home / 'bin/java'
subprocess.run([str(java), '-Xmx512m', '-cp', compiler, 'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
                '-classpath', runtime, '-d', str(classes), str(output / 'HtmlFormatter.kt'), str(helper), str(url), str(host), str(root / 'Tests/ReaderTests/HTMLFormatReference.kt')], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(classes) + ':' + runtime, '-d', str(classes), str(root / 'Tests/ReaderTests/HTMLFormatRhinoReference.java')], check=True, timeout=60)
unfrozen = False
for name, reference in [('HTMLFormatCases.json', 'HTMLFormatReferenceKt'), ('HTMLFormatRhinoCases.json', 'HTMLFormatRhinoReference')]:
    fixture = root / 'Tests/ReaderTests' / name
    actual = output / name
    subprocess.run([str(java), '-cp', str(classes) + ':' + runtime, reference, str(fixture), str(actual)], check=True, timeout=30)
    cases = json.loads(fixture.read_text())
    if any('expected' not in row for row in cases):
        print('Original HTML outputs generated; freeze before native implementation: ' + name)
        unfrozen = True
        continue
    if json.loads(actual.read_text()) != [row['expected'] for row in cases]:
        raise SystemExit('Original HTML output differs: ' + name)
    print('PASS pinned original HTML formatter: ' + str(len(cases)) + ' cases in ' + name)
if unfrozen:
    raise SystemExit('Original HTML outputs must be frozen before acceptance')
