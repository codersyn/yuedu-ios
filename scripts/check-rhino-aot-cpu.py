#!/usr/bin/env python3
"""Check separately built C CPU boundaries and a typed native-clock failure."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tests/RhinoAOTTests"
NORMAL = "PASS actual thread CPU cases=7; catch resistance, native work, cumulative calls, wait and recovery\n"
FAULT = "PASS actual unavailable CPU clock rejected before script\n"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--c-binary", type=Path, required=True)
    parser.add_argument("--c-sha256", required=True)
    parser.add_argument("--clock-failure-binary", type=Path, required=True)
    parser.add_argument("--clock-failure-sha256", required=True)
    args = parser.parse_args()
    lock = json.loads((FIXTURES / "RhinoCpuReference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Fixed CPU boundary input mismatch: " + name)
    if digest(ROOT / ".tmp/java-types-reference/rhino-1.8.1.jar") != lock["rhinoSHA256"]:
        raise RuntimeError("Fixed original Rhino mismatch")
    binaries = []
    for path, expected in [(args.c_binary, args.c_sha256), (args.clock_failure_binary, args.clock_failure_sha256)]:
        path = path.resolve()
        path.relative_to(ROOT / ".tmp")
        if digest(path) != expected:
            raise RuntimeError("Provided developer C binary mismatch")
        binaries.append(path)
    if binaries[0] == binaries[1]:
        raise RuntimeError("Normal and injected-failure binaries must be distinct")
    parent = ROOT / ".tmp/rhino-aot-cpu"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []

    def run(name, command, expected=None):
        process = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=30)
        (work / (name + ".log")).write_text(process.stdout + process.stderr)
        results.append({"name": name, "exit": process.returncode})
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        valid = (process.returncode == 0 and process.stdout == expected) if expected is not None else (
            process.returncode != 0 and not process.stdout.strip())
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)

    for index in range(5):
        run("provided-normal-" + str(index + 1), [str(binaries[0])], NORMAL)
        run("provided-clock-failure-" + str(index + 1), [str(binaries[1]), "clock-fail"], FAULT)
    run("provided-normal-negative", [str(binaries[0]), "wrong"])
    run("normal-cannot-pass-clock-failure", [str(binaries[0]), "clock-fail"])
    run("failed-clock-cannot-run-script", [str(binaries[1])])
    (work / "summary.json").write_text(json.dumps({"scope": lock["scope"], "cases": 7,
        "developerBudgetMilliseconds": 75, "results": results,
        "normalSHA256": digest(binaries[0]), "clockFailureSHA256": digest(binaries[1]),
        "rebuildVerified": False, "originalJvmParityVerified": False}, indent=2) + "\n")
    print("PASS seven actual thread CPU boundaries, typed unavailable clock and three negatives; " + str(work))


if __name__ == "__main__":
    main()
