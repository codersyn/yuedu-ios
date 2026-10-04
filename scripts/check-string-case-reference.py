#!/usr/bin/env python3
"""Fixed AOSP String comparison bodies, actual Rhino dispatch and ICU4J 76.1.

All dependencies are development references, never application runtime libraries.
"""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import struct

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', type=Path, required=True)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/string-case-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/StringCaseReference.lock.json').read_text())
for key in ['string', 'unicode', 'license', 'icuVersion', 'icu4j']:
    entry = lock[key]
    path = output / entry['file']
    if not path.is_file():
        if not args.download: raise SystemExit('Missing fixed case reference: ' + entry['file'])
        encoded = output / (entry['file'] + '.download')
        subprocess.run(['curl', '--fail', '--silent', '--show-error', '--http1.1', '--proto', '=https',
                        '--max-time', '30', '--max-filesize', '20000000', '--output', str(encoded), entry['url']], check=True, timeout=35)
        raw = encoded.read_bytes()
        path.write_bytes(base64.b64decode(raw, validate=True) if '?format=TEXT' in entry['url'] else raw)
    if path.stat().st_size > 20000000 or hashlib.sha256(path.read_bytes()).hexdigest() != entry['sha256']:
        raise SystemExit('Fixed case reference checksum/size mismatch: ' + entry['file'])
source = (output / lock['string']['file']).read_text()
if '#define U_ICU_VERSION "76.1"' not in (output / lock['icuVersion']['file']).read_text():
    raise SystemExit('Selected AOSP ICU version is not 76.1')

def method(signature):
    start = source.index('    public ' + signature)
    end = source.index('\n    }', start) + len('\n    }')
    return source[start:end].replace('(this == anotherString)', '(value == anotherString)').replace('.compare(this, str)', '.compare(value, str)').replace('Character.toUpperCase', 'SimpleCase.upper').replace('Character.toLowerCase', 'SimpleCase.lower')

start = source.index('    private static class CaseInsensitiveComparator')
end = source.index('\n    }', start) + len('\n    }')
comparator = source[start:end].replace('Character.toUpperCase', 'SimpleCase.upper').replace('Character.toLowerCase', 'SimpleCase.lower')
license_text = source[:source.index('package java.lang;')]
adapter = output / 'AndroidStringComparison.java'
adapter.write_text(license_text + '''
import java.util.Comparator;
import com.ibm.icu.lang.UCharacter;
public final class AndroidStringComparison {
    private final String value;
    public AndroidStringComparison(String value) { this.value = value; }
    private int length() { return value.length(); }
    private char charAt(int index) { return value.charAt(index); }
    public static final Comparator<String> CASE_INSENSITIVE_ORDER = new CaseInsensitiveComparator();
    private static final class SimpleCase {
        static char upper(char value) { return (char) UCharacter.toUpperCase(value); }
        static char lower(char value) { return (char) UCharacter.toLowerCase(value); }
    }
''' + comparator + '\n' + '\n'.join(method(s) for s in [
    'boolean equalsIgnoreCase(String anotherString) {', 'int compareToIgnoreCase(String str) {',
    'boolean regionMatches(int toffset, String other, int ooffset, int len) {',
    'boolean regionMatches(boolean ignoreCase, int toffset,']) + '\n}\n')
subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'), '--java-home', str(args.java_home),
                *(['--download'] if args.download else [])], check=True, timeout=120)
reference = root / '.tmp/java-types-reference'
java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
classpath = ':'.join([str(reference / java_lock['rhino']['file']), str(output / lock['icu4j']['file'])])
classes = output / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath,
                '-d', str(classes), str(adapter), str(root / 'Tests/ReaderTests/JavaTypesReference.java'),
                str(root / 'Tests/ReaderTests/StringCaseAndroidReference.java'),
                str(root / 'Tests/ReaderTests/StringCaseTablesReference.java')], check=True, timeout=60)
classpath = str(classes) + ':' + classpath
tables = output / 'tables.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'StringCaseTablesReference', str(tables)], check=True, timeout=30)
values = json.loads(tables.read_text())
mapped = [list(range(65536)), list(range(65536))]
for line in (output / lock['unicode']['file']).read_text().splitlines():
    fields = line.split(';')
    value = int(fields[0], 16)
    if value < 65536:
        for index, column in enumerate([12, 13]):
            if fields[column]: mapped[index][value] = int(fields[column], 16)
for index, name in enumerate(['upper', 'lower']):
    if values[name] != mapped[index]: raise SystemExit('UCD mapping differs from actual ICU4J: ' + name)
    digest = hashlib.sha256(struct.pack('<65536H', *values[name])).hexdigest()
    if digest != lock['bmpDigests'][name]: raise SystemExit('Original ICU BMP digest changed: ' + name)
subprocess.run(['python3', str(root / 'scripts/generate-string-case.py')], check=True, timeout=10)
fixture = root / 'Tests/ReaderTests/StringCaseReferenceCases.json'
desktop = output / 'desktop.json'
android = output / 'android.json'
for target, flags in [(desktop, []), (android, ['--android-case'])]:
    subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'JavaTypesReference', str(fixture), str(target), *flags], check=True, timeout=60)
cases = json.loads(fixture.read_text())
if json.loads(desktop.read_text()) != [item['expected'] for item in cases]:
    raise SystemExit('Desktop case reference differs; inspect ' + str(desktop.relative_to(root)))
if json.loads(android.read_text()) != [item.get('androidExpected', item['expected']) for item in cases]:
    raise SystemExit('AOSP case reference differs; inspect ' + str(android.relative_to(root)))
print('PASS original AOSP comparison bodies / Rhino / ICU4J 76.1: ' + str(len(cases)) +
      ' fixtures and all 65536 BMP upper/lower values; String storage remains a JDK binding')
