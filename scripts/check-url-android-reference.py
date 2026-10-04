#!/usr/bin/env python3
"""Execute original AOSP parsing in a test namespace, with all connection I/O forbidden."""
from pathlib import Path
import argparse, base64, hashlib, json, re, subprocess
parser = argparse.ArgumentParser(description='Pinned AOSP URL parsing reference; never opens connections')
parser.add_argument('--java-home', required=True, type=Path)
parser.add_argument('--download', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
cache = root / '.tmp/url-reference'
source = cache / 'android'
out = cache / 'android-built'
source.mkdir(parents=True, exist_ok=True)
out.mkdir(exist_ok=True)
classes = out / 'classes'
classes.mkdir(exist_ok=True)
# The desktop runner validates original Legado source and all compiler/runtime dependencies.
subprocess.run(['python3', str(root / 'scripts/check-url-reference.py'), '--java-home', str(args.java_home), *(['--download'] if args.download else [])], check=True, timeout=180)
lock = json.loads((root / 'Tests/ReaderTests/URLReference.lock.json').read_text())['android']
for item in lock['sources']:
    target = source / item['file']
    if not target.is_file():
        if not args.download: raise SystemExit('Missing Android URL source: ' + item['file'])
        encoded = source / (item['file'] + '.base64')
        subprocess.run(['curl', '--fail', '--location', '--http1.1', '--proto', '=https', '--proto-redir', '=https', '--max-time', '45', '--max-filesize', '1048576', '--silent', '--show-error', item['url'], '--output', str(encoded)], check=True, timeout=50)
        target.write_bytes(base64.b64decode(encoded.read_bytes(), validate=True))
    data = target.read_bytes()
    if len(data) > 1048576 or hashlib.sha256(data).hexdigest() != item['sha256'] or hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != item['gitBlob']:
        raise SystemExit('Android URL original source checksum mismatch: ' + item['file'])

# Preserve original parsing methods; replace only connection implementations, which must never run.
def block_end(text,start):
 depth=1;i=start+1;quote=None;comment=None
 while i<len(text):
  c=text[i];n=text[i:i+2]
  if comment=='line':
   if c=='\n':comment=None
  elif comment=='block':
   if n=='*/':comment=None;i+=1
  elif quote:
   if c=='\\':i+=1
   elif c==quote:quote=None
  elif n=='//':comment='line';i+=1
  elif n=='/*':comment='block';i+=1
  elif c in "\"'":quote=c
  elif c=='{':depth+=1
  elif c=='}':
   depth-=1
   if depth==0:return i
  i+=1
 raise ValueError('Unbalanced source body')
def forbid_connections(text):
 pattern=re.compile(r'\b(?:openConnection|createFileURLConnection)\s*\([^)]*\)\s*(?:throws\s+(?:java\.io\.)?IOException\s*)?\{')
 spans=[]
 for m in pattern.finditer(text):
  if m.group().startswith('openConnection') and text[max(0,m.start()-20):m.start()].strip().endswith('return'):continue
  start=m.end()-1;end=block_end(text,start);spans.append((start,end))
 for a,b in reversed(spans):text=text[:a]+'{ throw new UnsupportedOperationException("Reference network/file I/O is disabled"); }'+text[b+1:]
 return text
for name in ['URL','URLStreamHandler','IPAddressUtil','ParseUtil']:
 text=(source/(name+'.java')).read_text()
 text=re.sub(r'^package [^;]+;', 'package reference.android;\nimport java.net.*;',text, count=1,flags=re.M)
 text=text.replace('import sun.net.util.IPAddressUtil;','import reference.android.IPAddressUtil;').replace('import java.net.URL;','import reference.android.URL;')
 if name=='URL':
  for proto in ['file','ftp','jar']:text=text.replace('new sun.net.www.protocol.'+proto+'.Handler()', 'new '+proto.capitalize()+'Handler()')
  text=text.replace('com.android.okhttp.HttpHandler','reference.android.HttpHandler').replace('com.android.okhttp.HttpsHandler','reference.android.HttpsHandler')
 (out/(name+'.java')).write_text(forbid_connections(text) if name=='URL' else text)
for proto in ['file','ftp','jar']:
 text=(source/(proto+'-Handler.java')).read_text()
 text=re.sub(r'^package [^;]+;', 'package reference.android;\nimport java.net.*;',text,count=1,flags=re.M)
 text=text.replace('public class Handler ', 'public class '+proto.capitalize()+'Handler ')
 text=text.replace('java.net.URLStreamHandler','reference.android.URLStreamHandler').replace('import java.net.URL;','import reference.android.URL;').replace('import java.net.URLStreamHandler;','import reference.android.URLStreamHandler;').replace('sun.net.www.ParseUtil','reference.android.ParseUtil')
 (out/(proto.capitalize()+'Handler.java')).write_text(forbid_connections(text))
(out/'URLStreamHandlerFactory.java').write_text('package reference.android; public interface URLStreamHandlerFactory { URLStreamHandler createURLStreamHandler(String protocol); }\n')
for name in ['Http', 'Https']:
 text = (source / (name + 'Handler.java')).read_text()
 if re.search(r'\bparseURL\s*\(', text): raise SystemExit('Unexpected HTTP parser override')
 method = re.search(r'protected int getDefaultPort\(\)\s*\{', text)
 if not method: raise SystemExit('Missing original HTTP default port')
 end = block_end(text, method.end() - 1)
 default = text[method.start():end + 1]
 (out / (name + 'Handler.java')).write_text('package reference.android; import java.net.URLConnection; public class ' + name + 'Handler extends URLStreamHandler { protected URLConnection openConnection(URL value) { throw new UnsupportedOperationException("Reference I/O disabled"); } ' + default + '}\n')
(out/'JsURL.kt').write_text((cache/'JsURL.kt').read_text().replace('import java.net.URL\n','import reference.android.URL\n'))
rate=json.loads((root/'Tests/ReaderTests/SourceRateReference.lock.json').read_text()); rhino=json.loads((root/'Tests/ReaderTests/JavaTypesReference.lock.json').read_text())['rhino'];deps=root/'.tmp/source-rate-reference'
compiler=':'.join(str(deps/x['file']) for x in rate['artifacts'] if x['file']!='kotlinx-coroutines-core-jvm-1.10.2.jar')
runtime=':'.join(str(deps/x) for x in ['kotlin-stdlib-2.3.0.jar','annotations-13.0.jar',rate['stringFields']['artifact']['file']])+':'+str(root/'.tmp/java-types-reference'/rhino['file'])
java = args.java_home / 'bin/java'; javac = args.java_home / 'bin/javac'
exports=['--add-exports','java.base/sun.nio.cs=ALL-UNNAMED','--add-exports','java.base/sun.security.util=ALL-UNNAMED']
subprocess.run([str(javac), *exports, '-d', str(classes), *[str(out / (name + '.java')) for name in ['URL', 'URLStreamHandler', 'IPAddressUtil', 'ParseUtil', 'FileHandler', 'FtpHandler', 'JarHandler', 'HttpHandler', 'HttpsHandler', 'URLStreamHandlerFactory']]], check=True, timeout=60)
subprocess.run([str(java),'-Xmx512m','-cp',compiler,'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17','-classpath',str(classes)+':'+runtime,'-d',str(classes),str(out/'JsURL.kt'),str(cache/'Keep.kt'),str(cache/'URLHost.kt'),str(root/'Tests/ReaderTests/URLReference.kt')],check=True,timeout=60)
subprocess.run([str(javac),'-cp',str(classes)+':'+runtime,'-d',str(classes),str(root/'Tests/ReaderTests/URLRhinoReference.java')],check=True,timeout=60)
for name,reference in [('URLCases.json','URLReferenceKt'),('URLRhinoCases.json','URLRhinoReference')]:
 subprocess.run([str(java),*exports,'-cp',str(classes)+':'+runtime,reference,str(root/'Tests/ReaderTests'/name),str(out/name)],check=True,timeout=30)
 rows=json.loads((root/'Tests/ReaderTests'/name).read_text());actual=json.loads((out/name).read_text())
 if any('androidExpected' not in row for row in rows):
  raise SystemExit('Freeze original Android URL outputs before native implementation: ' + name)
 if actual != [row['androidExpected'] for row in rows]:
  raise SystemExit('Original Android URL output differs: ' + name)
 print('PASS pinned Android URL parsing: ' + str(len(rows)) + ' cases in ' + name + '; desktop differences: ' + str(sum(x['expected'] != y for x, y in zip(rows, actual))))
