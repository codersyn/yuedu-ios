#!/usr/bin/env python3
"""Check fixed AOSP Java/JNI/ICU regex with Rhino; JDK storage is not ART.

Downloads/builds are development-only, bounded and hash pinned. No book sources,
credentials, site requests or production regex dependencies are introduced.
"""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import ssl
import subprocess
import tarfile
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
project = Path(__file__).resolve().parents[1]
root = project / '.tmp/string-regex-reference'
root.mkdir(parents=True, exist_ok=True)
original_dir = root / 'original'
original_dir.mkdir(exist_ok=True)
jdk = args.java_home.resolve()
lock = json.loads((project / 'Tests/ReaderTests/StringRegexAndroidReference.lock.json').read_text())
if (lock['sdkVersion'], lock['targetSdkVersion'], lock['compatibilityChanges']) != (36, 36, [247079863, 288845345]):
    raise SystemExit('Unbound Android runtime metadata')
context = ssl.create_default_context(cafile=os.environ.get('SSL_CERT_FILE'))

def download(url, maximum):
    if not args.download: raise SystemExit('Missing fixed regex reference; use --download: ' + url)
    with urllib.request.urlopen(url, context=context, timeout=30) as response:
        value = response.read(maximum + 1)
    if len(value) > maximum: raise SystemExit('Reference download exceeds bound')
    return value

def verify(data, row):
    if hashlib.sha256(data).hexdigest() != row['sha256']:
        raise SystemExit('Fixed reference SHA-256 differs: ' + row['file'])
    if 'gitBlob' in row and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != row['gitBlob']:
        raise SystemExit('Fixed reference Git blob differs: ' + row['file'])

originals = {}
for row in lock['sources']:
    path = original_dir / row['file']
    if not path.is_file():
        url = row['url'] + ('' if '?format=TEXT' in row['url'] else '?format=TEXT')
        data = base64.b64decode(download(url, 4_000_000), validate=True)
        verify(data, row)
        path.write_bytes(data)
    verify(path.read_bytes(), row)
    originals[row['file']] = path
print('PASS fixed original Java / JNI / helper hashes:', len(originals), flush=True)
archive_row = lock['icuArchive']
archive = root / archive_row['file']
if not archive.is_file():
    data = download(archive_row['url'], 35_000_000)
    verify(data, archive_row)
    archive.write_bytes(data)
if archive.stat().st_size != archive_row['size']: raise SystemExit('Fixed ICU archive size differs')
verify(archive.read_bytes(), archive_row)
source_root = root / 'reference-src'
source_root.mkdir(exist_ok=True)
# Validate every original file, including Unicode data and common implementation.
# Existing source files are verified, never silently overwritten when modified.
with tarfile.open(archive, 'r:gz') as tar:
    members = tar.getmembers()
    if len(members) > 15000 or sum(row.size for row in members) > 350_000_000:
        raise SystemExit('ICU extraction exceeds bound')
    for row in members:
        relative = PurePosixPath(row.name)
        if relative.is_absolute() or '..' in relative.parts or not relative.parts or relative.parts[0] != 'icu':
            raise SystemExit('Unsafe ICU source path')
        if not row.isfile() and not row.isdir(): raise SystemExit('Unexpected ICU link or special file')
        target = source_root / row.name
        if target.is_symlink() or not target.resolve().is_relative_to(source_root.resolve()):
            raise SystemExit('Unsafe existing ICU cache path')
        if row.isdir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            data = tar.extractfile(row).read()
            if target.exists():
                if target.read_bytes() != data: raise SystemExit('Original ICU cache was modified: ' + row.name)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
                target.chmod(row.mode & 0o777)
icu_source = source_root / 'icu/source'
if '#define U_ICU_VERSION "76.1"' not in (icu_source / 'common/unicode/uvernum.h').read_text():
    raise SystemExit('Fixed ICU version differs')
for row in lock['icuRegexSources']:
    verify((icu_source / 'i18n' / row['file']).read_bytes(), row)
print('PASS entire fixed ICU 76.1 archive / 15 AOSP regex implementation hashes', flush=True)
build = root / 'reference-build'
build.mkdir(exist_ok=True)
with (root / 'icu-reference-compile.log').open('w') as log:
    subprocess.run([str(icu_source / 'runConfigureICU'), 'macOS', '--prefix=' + str(root / 'reference-install'),
        '--enable-static', '--disable-shared', '--with-data-packaging=static', '--disable-tests',
        '--disable-samples', '--disable-extras', '--disable-icuio'], cwd=build, stdout=log,
        stderr=subprocess.STDOUT, check=True, timeout=120)
    subprocess.run(['make', '-j4'], cwd=build, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=900)
subprocess.run(['python3', str(project / 'scripts/check-java-types-reference.py'), '--java-home', str(jdk),
                *(['--download'] if args.download else [])], check=True, timeout=120)
java_lock = json.loads((project / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())
jar = project / '.tmp/java-types-reference' / java_lock['rhino']['file']
verify(jar.read_bytes(), java_lock['rhino'])

out = root / 'jni-reference'
src = out / 'src'
include = out / 'include'
classes = out / 'classes'
headers = out / 'javac-headers'
for directory in [src, include, classes, headers]: directory.mkdir(parents=True, exist_ok=True)
def write(relative, text):
    path = src / relative
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path

for name in ['Pattern', 'Matcher', 'MatchResult', 'PatternSyntaxException', 'ASCII']:
    data = originals[name + '.java'].read_text()
    assert data.count('package java.util.regex;') == 1
    relocated = data.replace('package java.util.regex;', 'package dev.yuedu.reference.regex;')
    assert relocated.replace('package dev.yuedu.reference.regex;', 'package java.util.regex;') == data
    write('dev/yuedu/reference/regex/' + name + '.java', relocated)
for name in ['PatternNative', 'MatcherNative']:
    write('com/android/icu/util/regex/' + name + '.java', originals[name + '.java'].read_text())

# These are explicit development metadata/allocation bindings, not Android implementations.
metadata = {
 'android/compat/Compatibility.java': '''package android.compat;
public final class Compatibility {
 public static boolean isChangeEnabled(long id) {
  if (id == 247079863L || id == 288845345L) return true;
  throw new AssertionError("Unbound Android compatibility change: " + id);
 }
}''',
 'android/compat/annotation/ChangeId.java': 'package android.compat.annotation; public @interface ChangeId {}',
 'android/compat/annotation/EnabledSince.java': 'package android.compat.annotation; public @interface EnabledSince { int targetSdkVersion(); }',
 'dalvik/annotation/compat/VersionCodes.java': 'package dalvik.annotation.compat; public final class VersionCodes { public static final int UPSIDE_DOWN_CAKE = 34; }',
 'dalvik/system/VMRuntime.java': '''package dalvik.system;
public final class VMRuntime {
 private static final VMRuntime INSTANCE = new VMRuntime();
 public static VMRuntime getRuntime() { return INSTANCE; }
 public static int getSdkVersion() { return 36; }
 public int getTargetSdkVersion() { return 36; }
}''',
 'libcore/util/EmptyArray.java': 'package libcore.util; public final class EmptyArray { public static final String[] STRING = new String[0]; }',
 'libcore/api/IntraCoreApi.java': 'package libcore.api; public @interface IntraCoreApi {}',
 'dalvik/annotation/optimization/ReachabilitySensitive.java': 'package dalvik.annotation.optimization; public @interface ReachabilitySensitive {}',
 'libcore/util/NativeAllocationRegistry.java': '''package libcore.util;
import java.lang.ref.Cleaner;
public final class NativeAllocationRegistry {
 private static final Cleaner CLEANER = Cleaner.create();
 private final long finalizer;
 private NativeAllocationRegistry(long finalizer) { this.finalizer = finalizer; }
 public static NativeAllocationRegistry createMalloced(ClassLoader loader, long finalizer) { return new NativeAllocationRegistry(finalizer); }
 public Runnable registerNativeAllocation(Object referent, long address) {
  if (referent == null || address == 0) throw new IllegalArgumentException("Invalid native allocation");
  final long fn = finalizer;
  Cleaner.Cleanable cleanable = CLEANER.register(referent, () -> release(fn, address));
  return cleanable::clean;
 }
 private static native void release(long finalizer, long address);
}''',
 # Required solely by the original JniConstants all-class initializer; regex never invokes it.
 'com/android/icu/charset/CharsetICU.java': 'package com.android.icu.charset; public final class CharsetICU {}',
}
for name, text in metadata.items(): write(name, text)

def method(text, signature):
    start = text.index('    ' + signature)
    return text[start:text.index('\n    }', start) + len('\n    }')]

string = originals['String.java'].read_text()
write('AndroidStringRegex.java', string[:string.index('package java.lang;')] + '''
public final class AndroidStringRegex implements CharSequence {
 private final String value;
 public AndroidStringRegex(String value) { this.value = value; }
 public int length() { return value.length(); }
 public char charAt(int index) { return value.charAt(index); }
 public CharSequence subSequence(int start, int end) { return value.subSequence(start, end); }
 public String toString() { return value; }
 // Only adapts the original java.lang.String receiver to JDK String storage.
 private static final class Pattern {
  private final dev.yuedu.reference.regex.Pattern original;
  private Pattern(dev.yuedu.reference.regex.Pattern original) { this.original = original; }
  static boolean matches(String regex, AndroidStringRegex receiver) { return dev.yuedu.reference.regex.Pattern.matches(regex, receiver.value); }
  static String[] fastSplit(String regex, AndroidStringRegex receiver, int limit) { return dev.yuedu.reference.regex.Pattern.fastSplit(regex, receiver.value, limit); }
  static Pattern compile(String regex) { return new Pattern(dev.yuedu.reference.regex.Pattern.compile(regex)); }
  dev.yuedu.reference.regex.Matcher matcher(AndroidStringRegex receiver) { return original.matcher(receiver.value); }
  String[] split(AndroidStringRegex receiver, int limit) { return original.split(receiver.value, limit); }
 }
''' + '\n'.join(method(string, signature) for signature in [
 'public boolean matches(String regex) {',
 'public String replaceFirst(String regex, String replacement) {',
 'public String replaceAll(String regex, String replacement) {',
 'public String[] split(String regex, int limit) {',
 'public String[] split(String regex) {']) + '\n}\n')

write('OriginalRegexProbe.java', '''
import dev.yuedu.reference.regex.*;
import java.util.Arrays;
public final class OriginalRegexProbe {
 private static void check(boolean condition, String id) { if (!condition) throw new AssertionError(id); }
 public static void main(String[] args) {
  System.load(args[0]);
  check(new AndroidStringRegex("ab").matches("(a|ab)"), "full-match-backtracking");
  check(new AndroidStringRegex("a,b,,").split("[,]+", -1).length == 3, "general-split");
  check(new AndroidStringRegex("abc123").replaceAll("(?<word>[a-z]+)([0-9]+)", "${word}-$2").equals("abc-123"), "named-replacement");
  check(new AndroidStringRegex("\\ud800").matches("."), "unpaired-utf16");
  try { Pattern.compile("("); throw new AssertionError("missing-syntax-error"); }
  catch (PatternSyntaxException e) { check(e.getPattern().equals("("), "original-exception"); }
  Matcher m = Pattern.compile("(?<x>a+)").matcher("bbaaac").region(1, 5);
  check(m.find() && m.group("x").equals("aaa") && m.start() == 2, "original-matcher-state");
  check(Pattern.compile(",").splitAsStream("").count() == 1, "android34-switch");
  System.out.println("PASS unchanged AOSP Java / JNI / ICU 76.1 smoke; JDK storage and target 36 metadata bindings, not ART");
 }
}''')
subprocess.run([str(jdk / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8', '-d', str(classes),
 '-h', str(headers), *map(str, sorted(src.rglob('*.java')))], check=True, timeout=60)
print('PASS original Java methods compiled with package relocation only', flush=True)

for name, path in originals.items():
    if not name.endswith('.h') or name in {'IcuUtilities.h', 'JniConstants.h', 'MatcherState.h', 'ScopedJavaUnicodeString.h'}: continue
    target = include / 'nativehelper' / ('detail/' if name == 'signature_checker.h' else '') / name
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(path, target)

def header(name, text):
    target = include / name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text)

header('android/log.h', '''#pragma once
#include <cstdio>
#include <cstdarg>
#include <cstdlib>
#define ANDROID_LOG_VERBOSE 2
#define ANDROID_LOG_DEBUG 3
#define ANDROID_LOG_INFO 4
#define ANDROID_LOG_WARN 5
#define ANDROID_LOG_ERROR 6
#define ANDROID_LOG_FATAL 7
inline int __android_log_print(int, const char* tag, const char* format, ...) {
 std::fprintf(stderr, "%s: ", tag); va_list args; va_start(args, format);
 int result = std::vfprintf(stderr, format, args); va_end(args); return result;
}
inline int __android_log_write(int priority, const char* tag, const char* text) {
 return __android_log_print(priority, tag, "%s", text);
}
[[noreturn]] inline void __android_log_assert(const char* assertion, const char* tag, const char* format, ...) {
 std::fprintf(stderr, "%s assertion %s: ", tag, assertion); va_list args; va_start(args, format);
 std::vfprintf(stderr, format, args); va_end(args); std::abort();
}
''')
header('log/log.h', '#pragma once\n#include <android/log.h>\n#define ALOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)\n')
header('android-base/logging.h', '#pragma once\n#include <cstdio>\n#include <cstdlib>\n#define CHECK(value) do { if (!(value)) { std::fprintf(stderr, "CHECK failed: %s\\n", #value); std::abort(); } } while (0)\n')

cpp = []
for name in ['PatternNative', 'MatcherNative']:
    native = originals['com_android_icu_util_regex_' + name + '.cpp']
    javac_header = (headers / ('com_android_icu_util_regex_' + name + '.h')).read_text()
    exports = []
    declarations = re.findall(r'JNIEXPORT\s+(\w+)\s+JNICALL\s+(\w+)\s*\(([^;]+)\);', javac_header)
    assert len(declarations) == (4 if name == 'PatternNative' else 11)
    for return_type, exported, parameters in declarations:
        types = [part.strip() for part in parameters.split(',')]
        named = ', '.join(t + ' p' + str(i) for i, t in enumerate(types))
        values = ', '.join('p' + str(i) for i in range(len(types)))
        method_name = exported.removeprefix('Java_com_android_icu_util_regex_' + name + '_')
        exports.append('extern "C" JNIEXPORT ' + return_type + ' JNICALL ' + exported + '(' + named + ') { ' +
                       ('return ' if return_type != 'void' else '') + name + '_' + method_name + '(' + values + '); }')
    target = out / (name + '-exports.cpp')
    target.write_text('#include "' + str(native) + '"\n' + '\n'.join(exports) + '\n')
    cpp.append(target)

# JniConstants original body, solely relocate its exception class lookup.
constants = originals['JniConstants.cpp'].read_text()
assert constants.count('"java/util/regex/PatternSyntaxException"') == 1
target = out / 'JniConstants-relocated.cpp'
target.write_text(constants.replace('"java/util/regex/PatternSyntaxException"', '"dev/yuedu/reference/regex/PatternSyntaxException"'))
cpp += [target, originals['MatcherState.cpp'], originals['IcuUtilities.cpp']]
glue = out / 'allocation-binding.cpp'
glue.write_text('''#include <jni.h>
extern "C" JNIEXPORT void JNICALL Java_libcore_util_NativeAllocationRegistry_release(JNIEnv*, jclass, jlong fn, jlong address) {
 reinterpret_cast<void (*)(void*)>(fn)(reinterpret_cast<void*>(address));
}
extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM*, void*) { return JNI_VERSION_1_6; }
''')
cpp.append(glue)
library = out / 'liboriginalregex.dylib'
subprocess.run(['clang++', '-std=c++17', '-O2', '-dynamiclib',
 '-I' + str(include), '-I' + str(original_dir), '-I' + str(jdk / 'include'), '-I' + str(jdk / 'include/darwin'),
 '-I' + str(root / 'reference-src/icu/source/common'), '-I' + str(root / 'reference-src/icu/source/i18n'),
 *map(str, cpp), *[str(root / 'reference-build/lib' / name) for name in ['libicui18n.a', 'libicuuc.a', 'libicudata.a']],
 '-o', str(library)], check=True, timeout=60)
subprocess.run([str(jdk / 'bin/java'), '-Xcheck:jni', '-cp', str(classes), 'OriginalRegexProbe', str(library)], check=True, timeout=20)

subprocess.run([str(jdk / 'bin/javac'), '--release', '17', '-encoding', 'UTF-8',
 '-cp', str(classes) + ':' + str(jar), '-d', str(classes),
 str(project / 'Tests/ReaderTests/StringRegexAndroidReference.java')], check=True, timeout=60)
for fixture_name in ['StringRegexReferenceCases.json', 'StringSplitReferenceCases.json', 'StringRegexStateReferenceCases.json', 'StringRegexObjectReferenceCases.json']:
    fixture = project / 'Tests/ReaderTests' / fixture_name
    cases = json.loads(fixture.read_text())
    for name, flags in [('desktop', []), ('android', ['--android', str(library)])]:
        target = out / (fixture.stem + '-' + name + '-actual.json')
        subprocess.run([str(jdk / 'bin/java'), '-Xcheck:jni', '-cp', str(classes) + ':' + str(jar),
         'StringRegexAndroidReference', str(fixture), str(target), *flags], check=True, timeout=60)
        actual = json.loads(target.read_text())
        expected = [row.get('androidExpected', row['expected']) if flags else row['expected'] for row in cases]
        if len(actual) != len(expected): raise SystemExit('Original regex result count differs')
        for row, value, wanted in zip(cases, actual, expected):
            if value != wanted: raise SystemExit('Original regex output differs: ' + name + ' / ' + row['id'])
        print('PASS original regex / Rhino: ' + fixture.stem + ' / ' + name + ' / ' + str(len(cases)), flush=True)
print('PASS fixed AOSP Java / JNI / ICU 76.1 reference; JDK storage / SDK 36 metadata bindings, not ART or production iOS')
