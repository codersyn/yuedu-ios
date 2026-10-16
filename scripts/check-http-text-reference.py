#!/usr/bin/env python3
"""Compare HTTP text fixtures with fixed AOSP decoder callbacks, using private ICU."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]

def extract(source, marker):
    start = source.index(marker)
    opening = source.index('{', start)
    depth = 1
    end = opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]

def reference(reference_root, output, cases):
    lock = json.loads((ROOT / 'Tests/ReaderTests/HTTPTextReference.lock.json').read_text())
    for row in lock['files']:
        data = (reference_root / row['file']).read_bytes()
        if hashlib.sha256(data).hexdigest() != row['sha256'] or hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest() != row['gitBlob']:
            raise RuntimeError('Changed original reference: ' + row['file'])
    source = (reference_root / 'original-NativeConverter.cpp').read_text()
    functions = '\n'.join(extract(source, name) for name in [
        'struct DecoderCallbackContext', 'static void decoderReplaceCallback', 'static void CHARSET_DECODER_CALLBACK'])
    # The extracted struct ends at }, so append only its required semicolon.
    functions = functions.replace('}\nstatic void decoderReplaceCallback', '};\nstatic void decoderReplaceCallback')
    runner = r'''
#include <unicode/ucnv.h>
#include <unicode/ucnv_err.h>
#include <unicode/ucnv_cb.h>
#include <fstream>
#include <iostream>
#include <iterator>
#include <vector>
#define MAX_REPLACEMENT_LENGTH 32
''' + functions + r'''
int main(int argc,char **argv) {
 if(argc!=3)return 2;
 std::ifstream file(argv[1],std::ios::binary);std::string data((std::istreambuf_iterator<char>(file)),{});
 UErrorCode status=U_ZERO_ERROR;UConverter *c=ucnv_open(argv[2],&status);if(U_FAILURE(status))return 3;
 auto *context=new DecoderCallbackContext{};context->replacementChars[0]=0xfffd;context->replacementCharCount=1;
 context->onMalformedInput=decoderReplaceCallback;context->onUnmappableInput=decoderReplaceCallback;
 ucnv_setToUCallBack(c,CHARSET_DECODER_CALLBACK,context,nullptr,nullptr,&status);
 std::vector<UChar> output(data.size()*2+4);UChar *next=output.data();const char *input=data.data();
 ucnv_toUnicode(c,&next,output.data()+output.size(),&input,data.data()+data.size(),nullptr,true,&status);
 ucnv_close(c);if(U_FAILURE(status))return 4;
 std::cout<<"[";for(auto *unit=output.data();unit!=next;++unit){if(unit!=output.data())std::cout<<",";std::cout<<unsigned(*unit);}std::cout<<"]";
}
'''
    output.mkdir(parents=True, exist_ok=True)
    cpp = output / 'OriginalHTTPDecode.cpp'
    cpp.write_text(runner)
    icu = ROOT / '.build/android-regex'
    command = ['xcrun', 'clang++', '-std=c++17', '-O2', '-DU_STATIC_IMPLEMENTATION', '-DU_HAVE_LIB_SUFFIX=1', '-DU_LIB_SUFFIX_C_NAME=__yuedu',
               '-I' + str(icu / 'source/icu/source/common'), str(cpp), '-L' + str(icu / ('mac-' + __import__('platform').machine()) / 'lib'),
               '-licuuc_yuedu', '-licudata_yuedu', '-o', str(output / 'reference')]
    subprocess.run(command, check=True, timeout=60)
    results = []
    for row in cases:
        fixture = output / 'input.data'
        fixture.write_bytes(bytes(row['bytes']))
        result = subprocess.run([str(output / 'reference'), str(fixture), row['charset']], check=True, timeout=10, capture_output=True, text=True)
        results.append(json.loads(result.stdout))
    return results

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference-root', type=Path, required=True)
    parser.add_argument('--output', type=Path, default=ROOT / '.tmp/http-text-reference')
    args = parser.parse_args()
    cases = json.loads((ROOT / 'Tests/ReaderTests/HTTPTextReferenceCases.json').read_text())
    results = reference(args.reference_root, args.output, cases)
    for row, actual in zip(cases, results):
        if actual != row['expected']:
            raise RuntimeError('Original HTTP decoder differs: ' + row['id'])
    print('PASS fixed AOSP replacement callbacks / ICU 76.1:', len(results), 'cases; standalone native conversion, not ART')

if __name__ == '__main__':
    main()
