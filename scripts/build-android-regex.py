#!/usr/bin/env python3
"""Build checksum-pinned, private-symbol ICU and the bounded C bridge locally."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import ssl
import subprocess
import sys
import tarfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
LOCK = json.loads((ROOT / 'Vendor/ICU/source.lock.json').read_text())
CACHE = ROOT / '.build/android-regex'


def run(argv, cwd, log, env=None):
    with log.open('a') as stream:
        try:
            subprocess.run(argv, cwd=cwd, env=env, stdout=stream, stderr=subprocess.STDOUT,
                           check=True, timeout=900)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired):
            stream.flush()
            print('Native regex build failed; bounded compiler log: ' + str(log), file=sys.stderr)
            text = log.read_text(errors='replace')
            errors = [line for line in text.splitlines()
                      if 'error:' in line or ': ***' in line or 'Undefined symbols' in line or 'ld:' in line]
            print('\n'.join(errors)[:8000], file=sys.stderr)
            print(text[-16000:], file=sys.stderr)
            raise


def sources():
    CACHE.mkdir(parents=True, exist_ok=True)
    archive = CACHE / LOCK['file']
    if not archive.exists():
        # Only the pinned official HTTPS release is used, never an untrusted rule URL.
        ssl_context = ssl.create_default_context()
        local_ca = Path('/usr/local/etc/ca-certificates/cert.pem')
        if local_ca.exists():
            ssl_context.load_verify_locations(str(local_ca))
        with urllib.request.urlopen(LOCK['url'], context=ssl_context, timeout=60) as response:
            data = response.read(LOCK['size'] + 1)
        if len(data) != LOCK['size'] or hashlib.sha256(data).hexdigest() != LOCK['sha256']:
            raise RuntimeError('ICU official archive size/checksum mismatch')
        archive.write_bytes(data)
    if archive.stat().st_size != LOCK['size'] or hashlib.sha256(archive.read_bytes()).hexdigest() != LOCK['sha256']:
        raise RuntimeError('ICU cached archive checksum mismatch; cache is not replaced')
    destination = CACHE / 'source'
    expected_files = set()
    # Every source byte must still equal the authenticated archive before reuse.
    with tarfile.open(archive) as package:
        for member in package:
            path = Path(member.name)
            if path.is_absolute() or '..' in path.parts or member.issym() or member.islnk():
                raise RuntimeError('Unsafe archive entry')
            target = destination / path
            if not target.resolve().is_relative_to(destination.resolve()) or target.is_symlink():
                raise RuntimeError('Symlink in fixed ICU source cache')
            if member.isdir():
                target.mkdir(parents=True, exist_ok=True)
            elif member.isfile():
                expected_files.add(path.as_posix())
                data = package.extractfile(member).read()
                if target.exists():
                    if target.read_bytes() != data:
                        raise RuntimeError('Modified fixed ICU source: ' + member.name)
                else:
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes(data)
                    target.chmod(member.mode & 0o777)
            else:
                raise RuntimeError('Unsupported archive entry')
    actual_files = {p.relative_to(destination).as_posix() for p in destination.rglob('*') if p.is_file()}
    if actual_files != expected_files:
        raise RuntimeError('Added / removed fixed ICU source cache file')
    if (destination / 'icu/LICENSE').read_bytes() != (ROOT / 'Vendor/ICU/LICENSE').read_bytes():
        raise RuntimeError('ICU license differs from archive')
    return destination / 'icu/source'


def build(target, src):
    sdk = 'iphoneos' if target == 'ios' else 'macosx'
    sdk_path = subprocess.check_output(['xcrun', '--sdk', sdk, '--show-sdk-path'], text=True).strip()
    triple = 'arm64-apple-ios16.0' if target == 'ios' else platform.machine() + '-apple-macosx12.0'
    output = CACHE / (target + '-' + platform.machine())
    output.mkdir(parents=True, exist_ok=True)
    tool = subprocess.check_output(['xcrun', '--sdk', sdk, '--find', 'clang'], text=True).strip()
    fingerprint = {'archive': LOCK['sha256'], 'sdk': sdk_path, 'target': triple,
                   'compiler': subprocess.check_output([tool, '--version'], text=True), 'suffix': '_yuedu'}
    if target == 'ios':
        fingerprint['tools'] = False
    stamp = output / 'icu-build.json'
    log = output / 'build.log'
    libraries = [output / 'lib' / ('libicu' + name + '_yuedu.a') for name in ('i18n', 'uc', 'data')]
    if stamp.exists() and json.loads(stamp.read_text()) != fingerprint:
        raise RuntimeError('Build toolchain changed; choose a fresh task cache before rebuilding')
    if not stamp.exists() or not all(p.is_file() for p in libraries):
        env = os.environ.copy()
        flags = '-target ' + triple + ' -isysroot ' + sdk_path
        env.update(CC=tool + ' ' + flags, CXX=tool + '++ ' + flags,
                   CFLAGS='-O2 -fvisibility=hidden', CXXFLAGS='-O2 -fvisibility=hidden')
        options = ['--enable-static', '--disable-shared', '--with-data-packaging=static',
                   '--with-library-suffix=_yuedu', '--disable-tests', '--disable-samples',
                   '--disable-extras', '--disable-icuio', '--prefix=' + str(output / 'install')]
        if target == 'ios':
            host = build('mac', src)
            # pkgdata invokes system(); command-line tools run on the build Mac.
            options.extend(['--disable-tools', '--host=aarch64-apple-darwin', '--with-cross-build=' + str(host)])
            command = [str(src / 'configure')]
        else:
            command = [str(src / 'runConfigureICU'), 'macOS']
        run(command + options, output, log, env)
        run(['make', '-j4'], output, log, env)
        if not all(p.is_file() for p in libraries):
            raise RuntimeError('Missing private static ICU libraries; inspect ' + str(log))
        stamp.write_text(json.dumps(fingerprint, indent=2) + '\n')
    # Validate / rebuild the bridge for the current source before reusing it.
    bridge_flags = [tool + '++', '-std=c++17', '-O2', '-target', triple, '-isysroot', sdk_path,
         '-DU_STATIC_IMPLEMENTATION', '-DU_HAVE_LIB_SUFFIX=1', '-DU_LIB_SUFFIX_C_NAME=__yuedu',
         '-I' + str(src / 'common'), '-I' + str(src / 'i18n'),
         '-c', str(ROOT / 'Sources/CAndroidRegex/AndroidRegex.cpp'),
         '-o', str(output / 'AndroidRegex.o')]
    bridge = output / 'libYueduRegex.a'
    bridge_stamp = output / 'bridge-build.json'
    source_hashes = {p.name: hashlib.sha256(p.read_bytes()).hexdigest()
                     for p in (ROOT / 'Sources/CAndroidRegex').glob('*') if p.is_file()}
    bridge_identity = {'sources': source_hashes, 'compiler': fingerprint['compiler'], 'flags': bridge_flags}
    recorded = json.loads(bridge_stamp.read_text()) if bridge_stamp.exists() else None
    if recorded and recorded['identity'] == bridge_identity:
        if not bridge.exists() or hashlib.sha256(bridge.read_bytes()).hexdigest() != recorded['sha256']:
            raise RuntimeError('Modified current native regex archive')
    else:
        run(bridge_flags, ROOT, log)
        run(['xcrun', 'ar', 'rcs', str(bridge), str(output / 'AndroidRegex.o')], ROOT, log)
        bridge_stamp.write_text(json.dumps({'identity': bridge_identity,
            'sha256': hashlib.sha256(bridge.read_bytes()).hexdigest()}, indent=2) + '\n')
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', choices=['mac', 'ios'], default='mac')
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    with (CACHE / 'build.lock').open('a') as lease:
        fcntl.flock(lease, fcntl.LOCK_EX)
        print(build(args.target, sources()), flush=True)
