#!/usr/bin/env python3
"""Fixed AOSP String copy bodies and actual Rhino array/overload conversion.

String constructors/toCharArray and getCharsNoCheck are JDK development bindings,
not an Android runtime. Reference outputs never enter the application runtime.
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
out = root / '.tmp/string-array-reference'
out.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JavaStringAndroidReference.lock.json').read_text())
source = out / lock['file']
if not source.is_file():
    if not args.download: raise SystemExit('Missing fixed AOSP String array reference')
    encoded = out / 'String.java.download'
    subprocess.run(['curl', '--fail', '--silent', '--show-error', '--http1.1', '--proto', '=https',
                    '--max-time', '30', '--max-filesize', '4000000', '--output', str(encoded), lock['url']], check=True, timeout=35)
    source.write_bytes(base64.b64decode(encoded.read_bytes(), validate=True))
if source.stat().st_size > 4000000 or hashlib.sha256(source.read_bytes()).hexdigest() != lock['sha256']:
    raise SystemExit('Fixed AOSP String array checksum mismatch')
text = source.read_text()

def method(signature):
    start = text.index('    ' + signature)
    return text[start:text.index('\n    }', start) + len('\n    }')]

bodies = [method(signature) for signature in [
    'public void getChars(int srcBegin, int srcEnd, char dst[], int dstBegin) {',
    'public void getBytes(int srcBegin, int srcEnd, byte dst[], int dstBegin) {',
    'static void checkBoundsBeginEnd(int begin, int end, int length) {',
    'static void checkBoundsOffCount(int offset, int count, int length) {']]
license_text = text[:text.index('package java.lang;')]
(out / 'AndroidStringArray.java').write_text(license_text + '''
import java.nio.charset.Charset;
import java.io.UnsupportedEncodingException;
import java.util.Objects;
public final class AndroidStringArray {
    private final String value;
    public AndroidStringArray(String value) { this.value = value; }
    private int length() { return value.length(); }
    private char charAt(int index) { return value.charAt(index); }
    private void getCharsNoCheck(int begin, int end, char[] dst, int offset) { value.getChars(begin, end, dst, offset); }
    public byte[] getBytes() { return value.getBytes(java.nio.charset.StandardCharsets.UTF_8); }
    public byte[] getBytes(String charset) throws UnsupportedEncodingException { return value.getBytes(charset); }
    public byte[] getBytes(Charset charset) { return value.getBytes(charset); }
''' + '\n'.join(bodies) + '\n}\n')
subprocess.run(['python3', str(root / 'scripts/check-java-types-reference.py'), '--java-home', str(args.java_home),
                *(['--download'] if args.download else [])], check=True, timeout=120)
java_lock = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
jar = root / '.tmp/java-types-reference' / java_lock['rhino']['file']
if hashlib.sha256(jar.read_bytes()).hexdigest() != java_lock['rhino']['sha256']:
    raise SystemExit('Fixed Rhino checksum mismatch')
classes = out / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-cp', str(jar), '-d', str(classes),
                str(out / 'AndroidStringArray.java'), str(root / 'Tests/ReaderTests/StringArrayAndroidReference.java'),
                str(root / 'Tests/ReaderTests/JavaTypesReference.java')], check=True, timeout=60)
fixture = root / 'Tests/ReaderTests/StringArrayReferenceCases.json'
cases = json.loads(fixture.read_text())
for name, flags in [('desktop', []), ('android', ['--android-array'])]:
    target = out / (name + '-actual.json')
    subprocess.run([str(args.java_home / 'bin/java'), '-cp', str(classes) + ':' + str(jar), 'JavaTypesReference',
                    str(fixture), str(target), *flags], check=True, timeout=60)
    expected = [item.get('androidExpected', item['expected']) if flags else item['expected'] for item in cases]
    if json.loads(target.read_text()) != expected:
        raise SystemExit('Original String array ' + name + ' output differs')
print('PASS original AOSP String copy methods / Rhino arrays: ' + str(len(cases)) + ' synthetic cases; intrinsic storage remains JDK bindings')
