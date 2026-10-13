#!/usr/bin/env python3
"""Check original bindings and sealed scopes; optional C is built separately."""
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
    parser.add_argument("--c-binary", type=Path)
    parser.add_argument("--c-sha256")
    args = parser.parse_args()
    if bool(args.c_binary) != bool(args.c_sha256):
        parser.error("--c-binary and --c-sha256 must be supplied together")
    lock = json.loads((FIXTURES / "RhinoSharedScopeReference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(ROOT / name) != expected:
            raise RuntimeError("Fixed shared-scope reference mismatch: " + name)
    binary = None
    if args.c_binary:
        binary = args.c_binary.resolve()
        binary.relative_to(ROOT / ".tmp")
        if digest(binary) != args.c_sha256:
            raise RuntimeError("Provided developer C binary mismatch")
    java_home = args.java_home.resolve()
    parent = ROOT / ".tmp/rhino-aot-shared-scope"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    results = []
    fixture = ROOT / "Tests/ReaderTests/SharedScopeReferenceCases.json"
    rows = json.loads(fixture.read_text())
    expected = [row["expected"] for row in rows]
    if len(rows) != lock["cases"] or sum(len(row["rules"]) for row in rows) != lock["ruleCalls"]:
        raise RuntimeError("Fixed shared-scope case count mismatch")

    def run(name, command, values=False, negative=False, timeout=60):
        process = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
        (work / (name + ".log")).write_text(process.stdout + process.stderr)
        results.append({"name": name, "exit": process.returncode})
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        valid = process.returncode != 0 and not process.stdout.strip() if negative else process.returncode == 0
        if values:
            try:
                valid = valid and json.loads(process.stdout) == expected
            except ValueError:
                valid = False
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return process.stdout + process.stderr

    version = run("java-version", [str(java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("The fixed scope reference requires JDK 17")
    # This validates all original source/JAR hashes and recompiles original bindings.
    run("original-bindings-reference", ["python3", str(ROOT / "scripts/check-shared-scope-reference.py"),
        "--java-home", str(java_home)], timeout=180)
    text = (ROOT / "Tests/ReaderTests/SharedScopeReference.java").read_text()
    text = text.replace("public final class SharedScopeReference {",
        "public final class ProofSharedScopeMain {\n    private static final String FIXTURES = "
        + json.dumps(json.dumps(rows, ensure_ascii=True, separators=(",", ":")), ensure_ascii=True) + ";")
    text = text.replace("Files.readString(Path.of(args[0]), StandardCharsets.UTF_8)", "FIXTURES")
    text = text.replace("Files.writeString(Path.of(args[1]), Context.toString(json), StandardCharsets.UTF_8);",
                        "System.out.println(Context.toString(json));")
    for line in ["import java.nio.charset.StandardCharsets;\n", "import java.nio.file.Files;\n", "import java.nio.file.Path;\n"]:
        text = text.replace(line, "")
    text = text.replace("    public static void main(String[] args) throws Exception {",
        "    public static void main(String[] args) throws Exception {\n"
        "        if (args.length != 0) throw new AssertionError(\"Intentional shared scope input mismatch\");")
    source = work / "ProofSharedScopeMain.java"
    source.write_text(text)
    if digest(source) != lock["staticDriverSHA256"]:
        raise RuntimeError("Fixed trusted-input driver mismatch")
    original_classes = ROOT / ".tmp/shared-scope-reference/classes"
    rhino = ROOT / ".tmp/java-types-reference/rhino-1.8.1.jar"
    kotlin = ROOT / ".tmp/source-rate-reference/kotlin-stdlib-2.3.0.jar"
    classpath = ":".join(map(str, [original_classes, rhino, kotlin]))
    classes = work / "classes"
    classes.mkdir()
    run("compile-static-input", [str(java_home / "bin/javac"), "-cp", classpath, "-d", str(classes), str(source)])
    command = [str(java_home / "bin/java"), "-Xmx128m", "-cp", str(classes) + ":" + classpath,
               "ProofSharedScopeMain"]
    for index in range(5):
        run("original-" + str(index + 1), command, values=True)
    run("original-negative", command + ["wrong"], negative=True)
    if binary:
        for index in range(5):
            run("provided-c-" + str(index + 1), [str(binary)], values=True)
        run("provided-c-negative", [str(binary), "wrong"], negative=True)
    (work / "summary.json").write_text(json.dumps({"scope": lock["scope"], "cases": lock["cases"],
        "ruleCalls": lock["ruleCalls"], "results": results,
        "providedCBinarySHA256": digest(binary) if binary else None, "rebuildVerified": False}, indent=2) + "\n")
    print("PASS 116 original shared-scope cases / 173 rule calls"
        + (" and provided C output" if binary else "") + "; " + str(work))


if __name__ == "__main__":
    main()
