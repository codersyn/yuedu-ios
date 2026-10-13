#!/usr/bin/env python3
"""Development-only fixed TeaVM compiler regressions; does not build an iOS runtime."""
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
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--arrays", action="store_true", help="Check primitive/reference array element type propagation")
    mode.add_argument("--erased-arrays", action="store_true", help="Check array reads after Object/Fiber type erasure")
    mode.add_argument("--names", action="store_true", help="Check named-class dependency orders and primitive overload")
    args = parser.parse_args()
    java_home = args.java_home.resolve()
    repository = args.repository.resolve()
    repository.relative_to(ROOT / ".tmp")
    lock_name = ("CompilerNamedClassReference.lock.json" if args.names else
                 "CompilerErasedArrayReference.lock.json" if args.erased_arrays else
                 "CompilerArrayReference.lock.json" if args.arrays else "CompilerReference.lock.json")
    lock = json.loads((FIXTURES / lock_name).read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Frozen compiler input mismatch: " + name)
    jars = []
    for name, expected in lock["artifacts"].items():
        path = repository / name
        if digest(path) != expected:
            raise RuntimeError("Fixed compiler artifact mismatch: " + name)
        jars.append(str(path))
    original = args.source_cache.resolve() / lock["source"]["file"]
    if digest(original) != lock["source"]["sha256"]:
        raise RuntimeError("Fixed original compiler source mismatch")

    parent = ROOT / ".tmp/rhino-aot-compiler"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []

    def run(name, command, marker=None, fails=False):
        process = subprocess.run(command, cwd=work, capture_output=True, text=True, timeout=60)
        output = process.stdout + process.stderr
        (work / (name + ".log")).write_text(output)
        results.append({"name": name, "exit": process.returncode})
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        valid = process.returncode != 0 and "PASS " not in output if fails else process.returncode == 0
        if marker is not None:
            valid = valid and marker in output
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return output

    version = run("java-version", [str(java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("This fixed compiler reference requires JDK 17")
    array_mode = args.arrays or args.erased_arrays
    checker = lock.get("checkerFile", "CompilerCoroutineCheck.java")[:-5]
    source = work / (checker + ".java")
    shutil.copyfile(FIXTURES / source.name, source)
    classes = work / "checks"
    classes.mkdir()
    classpath = os.pathsep.join(jars)
    run("compile-checks", [str(java_home / "bin/javac"), "-cp", classpath,
                           "-d", str(classes), str(source)])
    command = [str(java_home / "bin/java"), "-cp", str(classes) + os.pathsep + classpath,
               checker]
    original_marker = "Named " if args.names else "actual OBJECT" if array_mode else "ArrayIndexOutOfBoundsException"
    secondary_arg = "long" if args.names else "double" if array_mode else "two"
    run("original-primary", command, marker=original_marker, fails=True)
    run("original-secondary", command + [secondary_arg], marker=original_marker, fails=True)

    patched_source = work / lock["source"]["file"]
    shutil.copyfile(original, patched_source)
    run("apply-fixed-patch", ["patch", "--fuzz=0", "--batch", str(patched_source),
                              str(FIXTURES / lock.get("patchFile", "Coroutine-liveness.patch"))])
    if digest(patched_source) != lock["source"]["patchedSHA256"]:
        raise RuntimeError("Patched compiler source mismatch")
    patched = work / "patched"
    patched.mkdir()
    run("compile-patch", [str(java_home / "bin/javac"), "-cp", classpath,
                          "-d", str(patched), str(patched_source)])
    command = [str(java_home / "bin/java"), "-cp",
               os.pathsep.join([str(patched), str(classes), classpath]), checker]
    marker = ("PASS 4 real named-class dependency orders/overloads and denied-class isolation" if args.names else
              "PASS 32 erased array opcode types" if args.erased_arrays else
              "PASS 16 original array element-only type edges" if args.arrays else
              "PASS 10 typed entry initClass suspension frames and resume states")
    for index in range(5):
        run("patched-typed-" + str(index + 1), command, marker=marker)
    secondary_marker = ("PASS 2 real named-class dependency orders/overloads and denied-class isolation" if args.names else
                        "PASS 4 erased array opcode types" if args.erased_arrays else
                        "PASS 2 original array element-only" if args.arrays else "PASS 5 typed entry initClass")
    run("patched-secondary", command + [secondary_arg], marker=secondary_marker)
    negative_marker = ("Intentional named-class mismatch" if args.names else
                       "Intentional erased array inference mismatch" if args.erased_arrays else
                       "Intentional array inference mismatch" if args.arrays else "Intentional compiler frame mismatch")
    run("patched-negative", command + ["wrong"], marker=negative_marker, fails=True)
    if args.erased_arrays:
        # Preserve the preceding array-only regression under the cumulative fix.
        previous = json.loads((FIXTURES / "CompilerArrayReference.lock.json").read_text())
        previous_checker = FIXTURES / previous["checkerFile"]
        if digest(previous_checker) != previous["fixtureSHA256"][previous_checker.name]:
            raise RuntimeError("Frozen preceding array input mismatch")
        run("compile-preceding-array-checks", [str(java_home / "bin/javac"), "-cp", classpath,
                                              "-d", str(classes), str(previous_checker)])
        previous_command = command[:-1] + [previous_checker.stem]
        run("patched-preceding-arrays", previous_command,
            marker="PASS 16 original array element-only type edges")
        run("patched-preceding-array-negative", previous_command + ["wrong"],
            marker="Intentional array inference mismatch", fails=True)
    summary = {"scope": lock["scope"], "cases": lock["cases"], "repetitions": 5,
               "originalFailures": 2, "results": results}
    (work / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print("PASS fixed compiler source, two original failures and " + str(lock["cases"]) + " typed inputs; " + str(work))


if __name__ == "__main__":
    main()
