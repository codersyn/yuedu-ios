#!/usr/bin/env python3
"""Compare static option syntax with the existing pinned development Gson jar."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
lock = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
artifact = next(value['artifact'] for value in lock.values() if isinstance(value, dict)
                and value.get('artifact', {}).get('file') == 'gson-2.13.2.jar')
jar = root / '.tmp/source-rate-reference' / artifact['file']
if not jar.is_file() or hashlib.sha256(jar.read_bytes()).hexdigest() != artifact['sha256']:
    raise SystemExit('Missing or changed pinned Gson development jar')
output = root / '.tmp/rule-json-reference'
output.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', str(jar), '-d', str(output),
                str(root / 'Tests/ReaderTests/RuleJSONReference.java')], check=True, timeout=30)
fixture = root / 'Tests/ReaderTests/RuleJSONReferenceCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(output) + ':' + str(jar),
                'RuleJSONReference', str(fixture), str(actual)], check=True, timeout=30)
if json.loads(actual.read_text()) != json.loads(fixture.read_text()):
    raise SystemExit('Original Gson results changed; inspect .tmp/rule-json-reference/actual.json')
print('PASS original Gson static rule JSON: ' + str(len(json.loads(actual.read_text()))) + ' cases')
