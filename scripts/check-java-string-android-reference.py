#!/usr/bin/env python3
"""Execute fixed AOSP String.replace bodies through actual Rhino overload dispatch.

JDK String storage/other methods and char replacement are explicit test bindings,
not an ART runtime. Nothing downloaded here enters the iOS application.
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
output = root / '.tmp/java-string-android-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JavaStringAndroidReference.lock.json').read_text())
source = output / lock['file']
if not source.is_file():
    if not args.download:
        raise SystemExit('Missing fixed AOSP String.java; use --download')
    encoded = output / 'source.base64'
    subprocess.run(['curl', '--fail', '--silent', '--show-error', '--http1.1', '--proto', '=https',
                    '--max-time', '30', '--max-filesize', '2097152', '--output', str(encoded), lock['url']],
                   check=True, timeout=35)
    source.write_bytes(base64.b64decode(encoded.read_bytes(), validate=True))
data = source.read_bytes()
if len(data) > 2097152 or hashlib.sha256(data).hexdigest() != lock['sha256']:
    raise SystemExit('Fixed AOSP String source checksum/size mismatch')
blob = hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest()
if blob != lock['gitBlob']:
    raise SystemExit('Fixed AOSP String Git blob mismatch')
original = data.decode('UTF-8')

def method(signature):
    start = original.index('    public String ' + signature + ' {')
    end = original.index('\n    }', start) + len('\n    }')
    # Bind the original String's native storage. CharSequence replacement body
    # (including its StringBuilder identity behavior) otherwise remains unchanged.
    return original[start:end].replace('return this;', 'return value;').replace('sb.append(this,', 'sb.append(value,')

char = method('replace(char oldChar, char newChar)')
sequence = method('replace(CharSequence target, CharSequence replacement)')
adapter = output / 'AndroidStringReplace.java'
license_text = original[:original.index('package java.lang;')]
adapter.write_text(license_text + '''
import java.util.Objects;
public final class AndroidStringReplace {
    private final String value;
    public AndroidStringReplace(String value) { this.value = value; }
    private int length() { return value.length(); }
    private char charAt(int index) { return value.charAt(index); }
    private int indexOf(String text) { return value.indexOf(text); }
    private int indexOf(String text, int from) { return value.indexOf(text, from); }
    private String doReplace(char before, char after) { return value.replace(before, after); }
''' + char + '\n' + sequence + '\n}\n')
subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'),
                '--java-home', str(args.java_home), *(['--download'] if args.download else [])],
               check=True, timeout=120)
java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
reference = root / '.tmp/java-types-reference'
jar = reference / java_lock['rhino']['file']
classes = output / 'classes'
classes.mkdir(exist_ok=True)
classpath = ':'.join([str(jar), str(reference / 'classes')])
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8',
                '-cp', classpath, '-d', str(classes), str(adapter),
                str(root / 'Tests/ReaderTests/JavaStringAndroidReference.java'),
                str(root / 'Tests/ReaderTests/JavaTypesReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/JavaTypesReferenceCases.json'
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + classpath,
                'JavaTypesReference', str(fixture), str(actual), '--android-string'], check=True, timeout=60)
cases = json.loads(fixture.read_text())
values = json.loads(actual.read_text())
if values != [case.get('androidExpected', case['expected']) for case in cases]:
    raise SystemExit('AOSP String.replace output differs; inspect ' + str(actual.relative_to(root)))
differences = sum('androidExpected' in case for case in cases)
print('PASS fixed AOSP String.replace / actual Rhino: ' + str(len(values)) +
      ' synthetic cases, ' + str(differences) + ' retained desktop differences; native storage is a JDK binding')
