#!/usr/bin/env python3
"""Actual fixed reader wrappers on JDK objects; Android/Okio are metadata only."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--java-home', type=Path, required=True)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/java-access-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/JavaAccessReference.lock.json').read_text())
rate = json.loads((root / 'Tests/ReaderTests/SourceRateReference.lock.json').read_text())
rhino = json.loads((root / 'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino']
dependencies = root / '.tmp/source-rate-reference'
artifacts = [(output, row) for row in lock['sources']]
artifacts += [(dependencies, row) for row in rate['artifacts']]
artifacts.append((root / '.tmp/java-types-reference', rhino))
for directory, row in artifacts:
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / row['file']
    if not path.is_file():
        if not args.download:
            raise SystemExit('Missing original Java access reference: ' + row['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https',
            '--proto-redir', '=https', '--max-time', '60', '--max-filesize', '60000000',
            '--silent', '--show-error', row['url'], '--output', str(path)], check=True, timeout=65)
    data = path.read_bytes()
    if len(data) > 60000000 or hashlib.sha256(data).hexdigest() != row['sha256']:
        raise SystemExit('Java access source/dependency checksum mismatch: ' + row['file'])
    if row.get('gitBlob') and hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != row['gitBlob']:
        raise SystemExit('Original Java access Git blob mismatch: ' + row['file'])

# Binding metadata only: none of these Android/Okio objects or methods is exercised.
# The cache binding preserves single-thread get/put/64-entry eviction used by the
# original matcher; it does not validate AndroidX concurrency or cache performance.
bindings = {
    'android/os/Build.java': 'package android.os; public final class Build {public static final class VERSION {public static final int SDK_INT=36;} public static final class VERSION_CODES {public static final int O=26;}}',
    'android/content/Context.java': 'package android.content; public abstract class Context {}',
    'okio/FileSystem.java': 'package okio; public abstract class FileSystem {}',
    'okio/FileHandle.java': 'package okio; public abstract class FileHandle {}',
    'okio/Path.java': 'package okio; public final class Path {}',
    'androidx/collection/LruCache.java': '''package androidx.collection;
import java.util.LinkedHashMap;
public final class LruCache<K,V> {
 private final int maximum; private final LinkedHashMap<K,V> cache=new LinkedHashMap<>(64,0.75f,true);
 public LruCache(int maximum){this.maximum=maximum;}
 public synchronized V get(K key){return cache.get(key);}
 public synchronized V put(K key,V value){V previous=cache.put(key,value);if(cache.size()>maximum)cache.remove(cache.keySet().iterator().next());return previous;}
}'''
}
metadata = output / 'metadata'
files = []
for name, text in bindings.items():
    path = metadata / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text + '\n')
    files.append(str(path))
classes = output / 'classes'
classes.mkdir(exist_ok=True)
subprocess.run([str(args.java_home / 'bin/javac'), '-d', str(classes), *files], check=True, timeout=30)
runtime = ':'.join([str(classes), str(dependencies / 'kotlin-stdlib-2.3.0.jar'),
    str(dependencies / 'annotations-13.0.jar'), str(root / '.tmp/java-types-reference' / rhino['file'])])
compiler = ':'.join(str(dependencies / row['file']) for row in rate['artifacts']
    if row['file'] != 'kotlinx-coroutines-core-jvm-1.10.2.jar')
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx512m', '-cp', compiler,
    'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler', '-no-stdlib', '-no-reflect', '-jvm-target', '17',
    '-classpath', runtime, '-d', str(classes),
    *[str(output / row['file']) for row in lock['sources']]], check=True, timeout=60)
subprocess.run([str(args.java_home / 'bin/javac'), '-cp', runtime, '-d', str(classes),
    str(root / 'Tests/ReaderTests/JavaAccessReference.java')], check=True, timeout=30)
fixture = root / 'Tests/ReaderTests/JavaAccessReferenceCases.json'
rows = json.loads(fixture.read_text())
if len({row['id'] for row in rows}) != len(rows):
    raise SystemExit('Duplicate Java access case ID')
actual = output / 'actual.json'
subprocess.run([str(args.java_home / 'bin/java'), '-Xmx128m', '-cp', runtime, 'JavaAccessReference',
    str(fixture), str(actual)], check=True, timeout=30)
if json.loads(actual.read_text()) != [row['expected'] for row in rows]:
    raise SystemExit('Original Java access outputs differ: ' + str(actual))
print('PASS fixed reader ClassShutter/WrapFactory and JDK objects: ' + str(len(rows))
    + ' cases; Android/Okio metadata only, no ART or complete engine acceptance')
