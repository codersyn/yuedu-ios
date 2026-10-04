#!/usr/bin/env python3
"""Verify/regenerate immutable, fixed Android BMP simple case mappings."""
import argparse
import hashlib
import json
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('--write', action='store_true', help='Explicitly regenerate the production mapping source')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
lock = json.loads((root / 'Tests/ReaderTests/StringCaseReference.lock.json').read_text())
for name in ['unicode', 'license']:
    data = (root / 'Vendor/UnicodeCase' / lock[name]['file']).read_bytes()
    if hashlib.sha256(data).hexdigest() != lock[name]['sha256']:
        raise SystemExit('Fixed Unicode source/license checksum mismatch: ' + name)
pairs = [{}, {}]
for line in (root / 'Vendor/UnicodeCase/UnicodeData.txt').read_text().splitlines():
    fields = line.split(';')
    value = int(fields[0], 16)
    if value < 65536:
        for index, column in enumerate([12, 13]):
            if fields[column]: pairs[index][str(value)] = int(fields[column], 16)
upper = json.dumps(pairs[0], separators=(',', ':'))
lower = json.dumps(pairs[1], separators=(',', ':'))
text = '''// Generated from fixed AOSP UnicodeData.txt; Unicode License V3 in Vendor/UnicodeCase/LICENSE.
// Do not edit mapping values. See StringCaseReference.lock.json and check-string-case-reference.py.
import Foundation

enum ScriptStringCase {
    static let javascript = #"""
    var caseUpperTable=Object.freeze(Object.assign(Object.create(null),UPPER)),caseLowerTable=Object.freeze(Object.assign(Object.create(null),LOWER));
    function caseUpper(value){var result=caseUpperTable[value];return result===undefined?value:result;}
    function caseLower(value){var result=caseLowerTable[value];return result===undefined?value:result;}
    function caseFold(value){return caseLower(caseUpper(value));}
    """#
}
'''.replace('UPPER', upper).replace('LOWER', lower)
target = root / 'Sources/LegadoReader/ScriptStringCase.swift'
if args.write: target.write_text(text)
elif target.read_text() != text: raise SystemExit('Production mapping differs from fixed Unicode data; do not hand-edit tables')
print('PASS fixed Unicode source/license and generated BMP mapping: ' + str(len(pairs[0])) + '/' + str(len(pairs[1])))
