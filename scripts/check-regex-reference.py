#!/usr/bin/env python3
"""Recheck synthetic replacement outputs using actual pinned JDK Pattern/Matcher."""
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
output = root / '.tmp/regex-reference'
output.mkdir(parents=True, exist_ok=True)
jars = []
for item in json.loads((root / 'Tests/ReaderTests/CryptoReference.lock.json').read_text())['artifacts']:
    if not item['file'].startswith(('json-smart-', 'accessors-smart-', 'asm-')):
        continue
    cached = root / '.tmp/crypto-reference' / item['file']
    target = cached if cached.is_file() else output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference jar: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '30', '--max-filesize', '4000000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True)
    if target.stat().st_size > 4000000 or hashlib.sha256(target.read_bytes()).hexdigest() != item['sha256']:
        raise SystemExit('Reference checksum/size mismatch: ' + item['file'])
    jars.append(str(target))
classpath = ':'.join(jars)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', classpath, '-d', str(output),
                str(root / 'Tests/ReaderTests/RegexRuleReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/RegexRuleReferenceCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(output) + ':' + classpath,
                'RegexRuleReference', str(fixture), str(actual)], check=True, timeout=60)
expected = [item['expected'] for item in json.loads(fixture.read_text())]
values = json.loads(actual.read_text())
if values != expected:
    raise SystemExit('Original replacement output differs; inspect .tmp/regex-reference/actual.json')
print('PASS actual JDK replacement reference: ' + str(len(values)) + ' synthetic cases')
