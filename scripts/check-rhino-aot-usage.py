#!/usr/bin/env python3
"""Compare fixed compiler AST results and a bounded dense-usage memory failure."""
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


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-home", type=Path, required=True)
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--source-cache", type=Path, required=True)
    args = parser.parse_args()
    java_home = args.java_home.resolve()
    repository = args.repository.resolve()
    repository.relative_to(ROOT / ".tmp")
    lock = json.loads((FIXTURES / "CompilerUsageReference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Frozen usage input mismatch: " + name)
    jars = []
    for name, expected in lock["artifacts"].items():
        path = repository / name
        if digest(path) != expected:
            raise RuntimeError("Fixed compiler artifact mismatch: " + name)
        jars.append(str(path))
    original = args.source_cache.resolve() / lock["source"]["file"]
    if digest(original) != lock["source"]["sha256"]:
        raise RuntimeError("Fixed original usage source mismatch")
    parent = ROOT / ".tmp/rhino-aot-usage"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []

    def run(name, command, matrix=False, marker=None, negative=False):
        process = subprocess.run(command, cwd=work, capture_output=True, text=True, timeout=60)
        output = process.stdout + process.stderr
        (work / (name + ".log")).write_text(output)
        results.append({"name": name, "exit": process.returncode})
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        valid = process.returncode != 0 and "PASS " not in output if negative else process.returncode == 0
        if matrix:
            valid = valid and hashlib.sha256(process.stdout.encode()).hexdigest() == lock["expectedSHA256"]
            valid = valid and len(process.stdout.splitlines()) == lock["expectedLines"]
        if marker:
            valid = valid and marker in output
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return output

    version = run("java-version", [str(java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("The fixed analysis requires JDK 17")
    classpath = os.pathsep.join(jars)
    classes = work / "checks"
    classes.mkdir()
    run("compile-checker", [str(java_home / "bin/javac"), "-cp", classpath, "-d", str(classes),
                            str(FIXTURES / "CompilerUsageSetCheck.java")])
    base = [str(java_home / "bin/java"), "-Xmx64m", "-cp", str(classes) + os.pathsep + classpath,
            "CompilerUsageSetCheck"]
    run("original-matrix", base, matrix=True)
    run("original-large", base + ["large"], marker="OutOfMemoryError", negative=True)
    source = work / original.name
    shutil.copyfile(original, source)
    run("apply-patch", ["patch", "--fuzz=0", "--batch", str(source), str(FIXTURES / "Dense-usage-set.patch")])
    if digest(source) != lock["source"]["patchedSHA256"]:
        raise RuntimeError("Patched usage source mismatch")
    patched = work / "patched"
    patched.mkdir()
    run("compile-patch", [str(java_home / "bin/javac"), "-cp", classpath, "-d", str(patched), str(source)])
    command = base[:]
    command[3] = os.pathsep.join([str(patched), str(classes), classpath])
    for index in range(5):
        run("patched-matrix-" + str(index + 1), command, matrix=True)
    run("patched-large", command + ["large"], marker="PASS 5000 actual definitions")
    run("patched-negative", command + ["wrong"], marker="Intentional usage analysis mismatch", negative=True)
    (work / "summary.json").write_text(json.dumps({"scope": lock["scope"], "cases": lock["cases"],
                                                   "memoryLimitMiB": 64, "results": results}, indent=2) + "\n")
    print("PASS 32 original analysis outputs, dense 64 MiB case and negative; " + str(work))


if __name__ == "__main__":
    main()
