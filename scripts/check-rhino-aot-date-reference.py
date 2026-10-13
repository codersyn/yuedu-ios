#!/usr/bin/env python3
"""Check fixed bare-Rhino UTC dates; an optional C binary must already be built separately."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tests/RhinoAOTTests"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-home", type=Path, required=True)
    parser.add_argument("--rhino", type=Path, required=True)
    parser.add_argument("--c-binary", type=Path)
    parser.add_argument("--c-sha256", help="Digest of the separately built developer binary")
    args = parser.parse_args()
    if bool(args.c_binary) != bool(args.c_sha256):
        parser.error("--c-binary and --c-sha256 must be supplied together")
    lock = json.loads((FIXTURES / "RhinoDateReference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Frozen date input/output mismatch: " + name)
    rhino = args.rhino.resolve()
    if digest(rhino) != lock["rhinoSHA256"]:
        raise RuntimeError("Fixed original Rhino mismatch")
    binary = None
    if args.c_binary:
        binary = args.c_binary.resolve()
        binary.relative_to(ROOT / ".tmp")
        if digest(binary) != args.c_sha256:
            raise RuntimeError("Provided developer C binary mismatch")
    java_home = args.java_home.resolve()
    parent = ROOT / ".tmp/rhino-aot-date"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []
    expected_output = (FIXTURES / "RhinoDate.expected.json").read_text()
    if len(json.loads(expected_output)) != lock["cases"]:
        raise RuntimeError("Fixed date case count mismatch")

    def run(name, command, dates=False, negative=False):
        process = subprocess.run(command, cwd=work, capture_output=True, text=True, timeout=60)
        (work / (name + ".log")).write_text(process.stdout + process.stderr)
        result = {"name": name, "exit": process.returncode}
        results.append(result)
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        if negative:
            valid = process.returncode != 0 and not process.stdout.strip()
        else:
            valid = process.returncode == 0 and (not dates or process.stdout == expected_output)
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return process.stdout + process.stderr

    version = run("java-version", [str(java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("The fixed date reference requires JDK 17")
    classes = work / "classes"
    classes.mkdir()
    run("compile-original-input", [str(java_home / "bin/javac"), "-cp", str(rhino),
                                   "-d", str(classes), str(FIXTURES / "ProofDateMain.java")])
    command = [str(java_home / "bin/java"), "-cp", str(classes) + ":" + str(rhino), "ProofDateMain"]
    for index in range(5):
        run("original-" + str(index + 1), command, dates=True)
    run("original-negative", command + ["wrong"], negative=True)
    if binary:
        for index in range(5):
            run("provided-c-" + str(index + 1), [str(binary)], dates=True)
        run("provided-c-negative", [str(binary), "wrong"], negative=True)
    summary = {"scope": lock["scope"], "cases": lock["cases"], "results": results,
               "providedCBinarySHA256": digest(binary) if binary else None,
               "rebuildVerified": False}
    (work / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print("PASS 168 original UTC date rows" + (" and provided C output" if binary else "") + "; " + str(work))


if __name__ == "__main__":
    main()
