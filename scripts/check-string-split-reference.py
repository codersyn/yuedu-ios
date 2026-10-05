#!/usr/bin/env python3
"""Check fixed Android fastSplit and actual Rhino String[] behavior.

Only fast-path inputs are compared. Native String storage/substring and
Character.isSurrogate use JDK bindings; this is not an Android runtime.
"""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
out = root / '.tmp/string-split-reference'
out.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/StringSplitAndroidReference.lock.json').read_text())
texts = {}
for item in lock['sources']:
    source = out / item['file']
    if not source.is_file():
        if not args.download: raise SystemExit('Missing fixed split reference: ' + item['file'])
        encoded = out / (item['file'] + '.download')
        subprocess.run(['curl', '--fail', '--silent', '--show-error', '--http1.1', '--proto', '=https',
                        '--max-time', '30', '--max-filesize', '4000000', '--output', str(encoded), item['url']], check=True, timeout=35)
        source.write_bytes(base64.b64decode(encoded.read_bytes(), validate=True))
    data = source.read_bytes()
    if len(data) > 4000000 or hashlib.sha256(data).hexdigest() != item['sha256']:
        raise SystemExit('Fixed split reference checksum mismatch: ' + item['file'])
    if hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Fixed split reference Git blob mismatch: ' + item['file'])
    texts[item['file']] = data.decode()

def method(text, signature):
    start = text.index('    ' + signature)
    return text[start:text.index('\n    }', start) + len('\n    }')]

pattern = texts['Pattern.java']
constant = next(line for line in pattern.splitlines() if 'private static final String FASTSPLIT_METACHARACTERS' in line)
license_text = pattern[:pattern.index('package java.util.regex;')]
(out / 'AndroidFastPattern.java').write_text(license_text + '''
public final class AndroidFastPattern {
    private static final class EmptyArray { static final String[] STRING = new String[0]; }
''' + constant + '\n' + method(pattern, 'public static String[] fastSplit(String re, String input, int limit) {') + '\n}\n')
string_text = texts['String.java']
license_text = string_text[:string_text.index('package java.lang;')]
(out / 'AndroidStringSplit.java').write_text(license_text + '''
public final class AndroidStringSplit {
    private final String value;
    public AndroidStringSplit(String value) { this.value = value; }
    // Binding for the original receiver, including substring identity.
    private static final class Pattern {
        static String[] fastSplit(String re, AndroidStringSplit input, int limit) { return AndroidFastPattern.fastSplit(re, input.value, limit); }
        static Pattern compile(String re) { throw new UnsupportedOperationException("General ICU Pattern is outside this fast-path reference"); }
        String[] split(AndroidStringSplit input, int limit) { throw new UnsupportedOperationException(); }
    }
''' + '\n'.join(method(string_text, signature) for signature in [
    'public String[] split(String regex, int limit) {', 'public String[] split(String regex) {']) + '\n}\n')
subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'), '--java-home', str(args.java_home),
                *(['--download'] if args.download else [])], check=True, timeout=120)
java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
jar = root / '.tmp/java-types-reference' / java_lock['rhino']['file']
if hashlib.sha256(jar.read_bytes()).hexdigest() != java_lock['rhino']['sha256']:
    raise SystemExit('Fixed Rhino checksum mismatch')
classes = out / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', str(jar), '-d', str(classes),
                str(out / 'AndroidFastPattern.java'), str(out / 'AndroidStringSplit.java'),
                str(root / 'Tests/ReaderTests/StringSplitAndroidReference.java'), str(root / 'Tests/ReaderTests/JavaTypesReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/StringSplitReferenceCases.json'
cases = json.loads(fixture.read_text())
for name, flags in [('desktop', []), ('android', ['--android-split'])]:
    target = out / (name + '-actual.json')
    subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + str(jar), 'JavaTypesReference',
                    str(fixture), str(target), *flags], check=True, timeout=60)
    expected = [item.get('androidExpected', item['expected']) if flags else item['expected'] for item in cases]
    if json.loads(target.read_text()) != expected:
        raise SystemExit('Original String split ' + name + ' output differs')
print('PASS original Android fastSplit / Rhino String[]: ' + str(len(cases)) + ' synthetic cases; general ICU Pattern and ART are separate')
