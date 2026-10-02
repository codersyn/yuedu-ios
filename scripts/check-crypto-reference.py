#!/usr/bin/env python3
"""Recheck actual Hutool cipher vectors with pinned test-only jars and an existing JDK."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--java-home', required=True)
parser.add_argument('--download', action='store_true')
parser.add_argument('--native-signatures', type=Path, help='Verify native signature output with the original Hutool implementation')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
output = root / '.tmp/crypto-reference'
output.mkdir(parents=True, exist_ok=True)
lock = json.loads((root / 'Tests/ReaderTests/CryptoReference.lock.json').read_text())
jars = []
for item in lock['artifacts']:
    target = output / item['file']
    if not target.is_file():
        if not args.download:
            raise SystemExit('Missing pinned reference jar: ' + item['file'])
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https',
                        '--max-time', '30', '--max-filesize', '4000000', '--silent', '--show-error',
                        item['url'], '--output', str(target)], check=True)
    if target.stat().st_size > 4000000 or hashlib.sha256(target.read_bytes()).hexdigest() != item['sha256']:
        raise SystemExit('Reference jar checksum/size mismatch: ' + item['file'])
    jars.append(str(target))
jdk = Path(args.java_home)
subprocess.run([str(jdk / 'bin/javac'), '-cp', ':'.join(jars), '-d', str(output),
                str(root / 'Tests/ReaderTests/CryptoReference.java')], check=True)
fixture = root / 'Tests/ReaderTests/CryptoReferenceCases.json'
result = subprocess.run([str(jdk / 'bin/java'), '-cp', str(output) + ':' + ':'.join(jars),
                         'CryptoReference', str(fixture)], capture_output=True, text=True, check=True)
value = json.loads(result.stdout)
if value != json.loads(fixture.read_text()):
    raise SystemExit('Original crypto reference changed; inspect the difference locally without printing key material')
print('PASS Hutool 5.8.22 reference: 180 cipher cases, RSA ciphertext/signature and 54 ECDSA signature/key cases')
print('Cipher vectors use explicit AES/Blowfish algorithm keys; Android key-factory/provider equivalence is separate')
if args.native_signatures:
    result = subprocess.run([str(jdk / 'bin/java'), '-cp', str(output) + ':' + ':'.join(jars),
                             'CryptoReference', str(fixture), str(args.native_signatures)], capture_output=True, text=True, check=True)
    print(result.stdout.strip())
