#!/usr/bin/env python3
"""Original AOSP String/Character whitespace bodies and actual Rhino conversion.

JDK String storage/doRepeat and matching ICU4J non-BMP native binding are explicit
development bindings; no Android runtime or application dependency is claimed.
"""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', type=Path, required=True)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
out = root / '.tmp/string-space-reference'
out.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/StringSpaceReference.lock.json').read_text())
case_lock = json.loads((root / 'Tests/ReaderTests/StringCaseReference.lock.json').read_text())
for name in ['string', 'utf16', 'character', 'native', 'icu4j']:
    entry = lock[name] if name in lock else case_lock[name]
    path = out / entry['file']
    if not path.exists():
        if not args.download: raise SystemExit('Missing fixed whitespace reference: ' + entry['file'])
        encoded = out / (entry['file'] + '.download')
        subprocess.run(['curl', '--fail', '--silent', '--show-error', '--http1.1', '--proto', '=https',
                        '--max-time', '30', '--max-filesize', '20000000', '--output', str(encoded), entry['url']], check=True, timeout=35)
        raw = encoded.read_bytes()
        path.write_bytes(base64.b64decode(raw, validate=True) if '?format=TEXT' in entry['url'] else raw)
    if path.stat().st_size > 20000000 or hashlib.sha256(path.read_bytes()).hexdigest() != entry['sha256']:
        raise SystemExit('Original whitespace source/dependency mismatch: ' + name)

def method(source, signature, last=False):
    start = source.rindex('    ' + signature) if last else source.index('    ' + signature)
    return source[start:source.index('\n    }', start) + len('\n    }')]

string = (out / case_lock['string']['file']).read_text()
utf16 = (out / lock['utf16']['file']).read_text()
character = (out / lock['character']['file']).read_text()
native = (out / lock['native']['file']).read_text()
start = native.index('Character_isWhitespaceImpl(')
if 'return u_isWhitespace(codePoint);' not in native[start:native.index('\n}', start)]:
    raise SystemExit('Fixed native whitespace function differs from the selected ICU binding')
license_string = string[:string.index('package java.lang;')]
license_character = character[:character.index('package java.lang;')]
license_utf16 = utf16[:utf16.index('package java.lang;')]
char_method = method(character, 'public static boolean isWhitespace(int codePoint) {', last=True)
(out / 'AndroidWhitespaceCharacter.java').write_text(license_character + '''
import com.ibm.icu.lang.UCharacter;
public final class AndroidWhitespaceCharacter {
    private static boolean isWhitespaceImpl(int codePoint) { return UCharacter.isWhitespace(codePoint); }
''' + char_method + '\n}\n')
space_methods = []
for signature in ['public static int indexOfNonWhitespace(String value) {', 'public static int lastIndexOfNonWhitespace(String value) {',
                  'public static String strip(String value) {', 'public static String stripLeading(String value) {',
                  'public static String stripTrailing(String value) {', 'public static String newString(String val, int index, int len) {']:
    space_methods.append(method(utf16, signature).replace('Character.isWhitespace', 'AndroidWhitespaceCharacter.isWhitespace'))
(out / 'AndroidStringWhitespace.java').write_text(license_utf16 + 'public final class AndroidStringWhitespace {\n' + '\n'.join(space_methods) + '\n}\n')
methods = []
for name in ['strip()', 'stripLeading()', 'stripTrailing()', 'repeat(int count)']:
    methods.append(method(string, 'public String ' + name + ' {').replace('StringUTF16.', 'AndroidStringWhitespace.').replace('(this)', '(value)').replace('return ret == null ? this : ret;', 'return ret == null ? value : ret;').replace('return this;', 'return value;'))
methods.append(method(string, 'public boolean isBlank() {'))
(out / 'AndroidStringSpace.java').write_text(license_string + '''
public final class AndroidStringSpace {
    private final String value;
    public AndroidStringSpace(String value) { this.value = value; }
    private int length() { return value.length(); }
    private int indexOfNonWhitespace() { return AndroidStringWhitespace.indexOfNonWhitespace(value); }
    private String doRepeat(int count) { return value.repeat(count); }
''' + '\n'.join(methods) + '\n}\n')
ref = root / '.tmp/java-types-reference'
subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'), '--java-home', str(args.java_home),
                *(['--download'] if args.download else [])], check=True, timeout=120)
java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
jar = ref / java_lock['rhino']['file']
if hashlib.sha256(jar.read_bytes()).hexdigest() != java_lock['rhino']['sha256']: raise SystemExit('Rhino reference checksum mismatch')
classes = out / 'classes'
classes.mkdir(exist_ok=True)
classpath = ':'.join([str(jar), str(out / case_lock['icu4j']['file'])])
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', classpath, '-d', str(classes),
                *[str(out / (name + '.java')) for name in ['AndroidWhitespaceCharacter', 'AndroidStringWhitespace', 'AndroidStringSpace']],
                str(root / 'Tests/ReaderTests/StringSpaceAndroidReference.java'), str(root / 'Tests/ReaderTests/StringSpaceTablesReference.java'),
                str(root / 'Tests/ReaderTests/JavaTypesReference.java')], check=True, timeout=60)
classpath = str(classes) + ':' + classpath
tables = out / 'tables.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'StringSpaceTablesReference', str(tables)], check=True, timeout=30)
values = json.loads(tables.read_text())
if values != lock['whitespace']: raise SystemExit('Original all-codepoint whitespace values differ from the frozen reference')
fixture = root / 'Tests/ReaderTests/StringSpaceReferenceCases.json'
cases = json.loads(fixture.read_text())
for name, flags in [('desktop', []), ('android', ['--android-space'])]:
    target = out / (name + '-actual.json')
    subprocess.run([str(args.java_home / 'bin/java'), '-cp', classpath, 'JavaTypesReference', str(fixture), str(target), *flags], check=True, timeout=60)
    expected = [case.get('androidExpected', case['expected']) if flags else case['expected'] for case in cases]
    if json.loads(target.read_text()) != expected: raise SystemExit('Original String whitespace/repeat ' + name + ' output differs')
print('PASS original AOSP String/Character/Rhino: ' + str(len(cases)) + ' fixtures and all 1114112 Unicode code points; storage/doRepeat remain JDK bindings')
