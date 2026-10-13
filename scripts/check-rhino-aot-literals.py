#!/usr/bin/env python3
"""Check fixed C string generation against every nonsurrogate BMP code unit."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tests/RhinoAOTTests"
MARKER = "PASS 63488 actual C UTF-16 literal units and chunk boundaries"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-home", type=Path, required=True)
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--source-cache", type=Path, required=True)
    parser.add_argument("--clang", type=Path, default=Path("/usr/bin/clang"))
    args = parser.parse_args()
    repository = args.repository.resolve()
    repository.relative_to(ROOT / ".tmp")
    lock = json.loads((FIXTURES / "CompilerLiteralReference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Frozen literal input mismatch: " + name)
    jars = []
    for name, expected in lock["artifacts"].items():
        path = repository / name
        if digest(path) != expected:
            raise RuntimeError("Fixed compiler artifact mismatch: " + name)
        jars.append(str(path))
    original = args.source_cache.resolve() / lock["source"]["file"]
    if digest(original) != lock["source"]["sha256"]:
        raise RuntimeError("Fixed original literal source mismatch")
    parent = ROOT / ".tmp/rhino-aot-literals"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []

    def run(name, command, failure=None, expected=None):
        process = subprocess.run(command, cwd=work, capture_output=True, text=True, timeout=60)
        output = process.stdout + process.stderr
        (work / (name + ".log")).write_text(output)
        results.append({"name": name, "exit": process.returncode})
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        valid = process.returncode == 0
        if failure is not None:
            valid = process.returncode != 0 and "PASS " not in output and failure in output
        if expected is not None:
            valid = valid and process.stdout == expected
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return process.stdout, output

    java_home = args.java_home.resolve()
    _, version = run("java-version", [str(java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("The fixed compiler requires JDK 17")
    run("clang-version", [str(args.clang.resolve()), "--version"])
    classpath = os.pathsep.join(jars)
    checks = work / "checks"
    checks.mkdir()
    run("compile-checker", [str(java_home / "bin/javac"), "-cp", classpath, "-d", str(checks),
                            str(FIXTURES / "CompilerLiteralCheck.java")])
    base = [str(java_home / "bin/java"), "-Xmx64m", "-cp", str(checks) + os.pathsep + classpath,
            "CompilerLiteralCheck"]
    text, _ = run("original-generate", base)
    c_original = work / "original.c"
    c_original.write_text(text)
    clang = [str(args.clang.resolve()), "-std=c11", "-O2"]
    run("original-compile", clang + [str(c_original), "-o", str(work / "original")],
        failure="universal character name refers to a control character")
    source = work / original.name
    shutil.copyfile(original, source)
    run("apply-patch", ["patch", "--fuzz=0", "--batch", str(source), str(FIXTURES / "C-control-literals.patch")])
    if digest(source) != lock["source"]["patchedSHA256"]:
        raise RuntimeError("Patched literal source mismatch")
    patched = work / "patched"
    patched.mkdir()
    run("compile-patch", [str(java_home / "bin/javac"), "-cp", classpath, "-d", str(patched), str(source)])
    command = base[:]
    command[3] = os.pathsep.join([str(patched), str(checks), classpath])
    text, _ = run("patched-generate", command)
    if hashlib.sha256(text.encode()).hexdigest() != lock["generatedCSHA256"]:
        raise RuntimeError("Fixed generated C mismatch")
    c_patched = work / "patched.c"
    c_patched.write_text(text)
    binary = work / "literal-check"
    run("patched-compile", clang + [str(c_patched), "-o", str(binary)])
    for index in range(5):
        run("patched-run-" + str(index + 1), [str(binary)], expected=MARKER + "\n")
    run("patched-negative", [str(binary), "wrong"], failure="")
    (work / "summary.json").write_text(json.dumps({"scope": lock["scope"], "codeUnits": 63488,
        "binarySHA256": digest(binary), "results": results}, indent=2) + "\n")
    print("PASS original C rejection, 63488 code units, five runs and negative; " + str(work))


if __name__ == "__main__":
    main()
