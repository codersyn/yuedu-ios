#!/usr/bin/env python3
"""Development-only fixed JDK / actual TeaVM C lock and monitor regression."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
import zipfile


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tests/RhinoAOTTests"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-home", type=Path, required=True)
    parser.add_argument("--maven", type=Path, required=True)
    parser.add_argument("--repository", type=Path, required=True)
    parser.add_argument("--source-cache", type=Path, required=True,
                        help="Directory containing the fixed TObject.java; read only")
    args = parser.parse_args()
    args.java_home = args.java_home.resolve()
    lock = json.loads((FIXTURES / "Reference.lock.json").read_text())
    for name, expected in lock["fixtureSHA256"].items():
        if digest(FIXTURES / name) != expected:
            raise RuntimeError("Frozen fixture mismatch: " + name)
    repository = args.repository.resolve()
    repository.relative_to(ROOT / ".tmp")
    for artifact, expected in lock["teavmArtifacts"].items():
        jar = repository / "org/teavm" / artifact / lock["teavmVersion"] / (
            artifact + "-" + lock["teavmVersion"] + ".jar")
        if digest(jar) != expected:
            raise RuntimeError("Fixed TeaVM artifact mismatch: " + artifact)
    original = args.source_cache.resolve() / "TObject.java"
    source_lock = next(x for x in lock["referenceSources"] if x["name"] == "TObject.java")
    if digest(original) != source_lock["sha256"]:
        raise RuntimeError("Fixed TObject source mismatch")

    parent = ROOT / ".tmp/rhino-aot-locks"
    parent.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="run-", dir=parent))
    env = dict(os.environ, JAVA_HOME=str(args.java_home.resolve()))
    results = []

    def run(name, command, timeout=120, expected=0, marker=None):
        started = time.monotonic()
        process = subprocess.run(command, cwd=work, env=env, capture_output=True,
                                 text=True, timeout=timeout)
        output = process.stdout + process.stderr
        (work / (name + ".log")).write_text(output)
        record = {"name": name, "exit": process.returncode,
                  "seconds": round(time.monotonic() - started, 3),
                  "warningCount": output.count("warning:")}
        results.append(record)
        (work / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        if expected == "failure":
            valid = process.returncode != 0 and "PASS " not in output
        else:
            valid = process.returncode == expected
        if marker is not None:
            valid = valid and marker in output
        if not valid:
            raise RuntimeError("Failed " + name + "; inspect " + str(work / (name + ".log")))
        print("CHECK " + name + ": exit=" + str(process.returncode), flush=True)
        return output

    version = run("java-version", [str(args.java_home / "bin/java"), "-version"])
    if not re.search(r'version "17[.\"]', version):
        raise RuntimeError("This fixed reference requires JDK 17")
    version = run("maven-version", [str(args.maven.resolve()), "--version"])
    if "Apache Maven " + lock["mavenVersion"] not in version:
        raise RuntimeError("This compiler check requires fixed Maven " + lock["mavenVersion"])
    settings = work / "settings.xml"
    settings.write_text('<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0"/>\n')

    sources = work / "src/main/java"
    package = sources / "org/teavm/classlib/java/util/concurrent/locks"
    package.mkdir(parents=True)
    shutil.copyfile(FIXTURES / "TStampedLock.java", package / "TStampedLock.java")
    for name in ["ProofStampedLockMain.java", "ProofMonitorMain.java"]:
        shutil.copyfile(FIXTURES / name, sources / name)
    target_object = sources / "org/teavm/classlib/java/lang/TObject.java"
    target_object.parent.mkdir(parents=True)
    shutil.copyfile(original, target_object)
    jvm = work / "jvm"
    jvm.mkdir()
    run("jvm-compile", [str(args.java_home / "bin/javac"), "-d", str(jvm),
                        str(package / "TStampedLock.java"),
                        str(sources / "ProofStampedLockMain.java"),
                        str(sources / "ProofMonitorMain.java")])
    java = [str(args.java_home / "bin/java"), "-cp", str(jvm)]
    lock_marker = "checks=564; writes=180"
    monitor_marker = "cleared flag; checks=7"
    run("jdk-lock", java + ["ProofStampedLockMain", "jdk"], marker=lock_marker)
    run("jvm-lock", java + ["ProofStampedLockMain"], marker=lock_marker)
    run("jdk-monitor", java + ["ProofMonitorMain"], marker=monitor_marker)
    run("jvm-negative", java + ["ProofStampedLockMain", "wrong"], expected="failure",
        marker="Stamped lock mismatch")

    def pom(name, main_class, overlay):
        path = work / (name + ".xml")
        path.write_text('''<project xmlns="http://maven.apache.org/POM/4.0.0">
<modelVersion>4.0.0</modelVersion><groupId>local.yuedu.check</groupId>
<artifactId>rhino-lock-check</artifactId><version>1</version>
<properties><maven.compiler.release>17</maven.compiler.release>
<project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
<dependencies>
<dependency><groupId>local.yuedu.check</groupId><artifactId>lock-overlay</artifactId><version>1</version>
<scope>system</scope><systemPath>${project.basedir}/''' + overlay + '''</systemPath></dependency>
<dependency><groupId>org.teavm</groupId><artifactId>teavm-classlib</artifactId><version>0.16.0</version></dependency>
</dependencies><build><plugins>
<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.13.0</version></plugin>
<plugin><groupId>org.teavm</groupId><artifactId>teavm-maven-plugin</artifactId><version>0.16.0</version>
<executions><execution><goals><goal>compile</goal></goals><phase>process-classes</phase></execution></executions>
<configuration><mainClass>''' + main_class + '''</mainClass><targetType>C</targetType>
<targetDirectory>${project.build.directory}/''' + name + '''</targetDirectory>
<optimizationLevel>SIMPLE</optimizationLevel></configuration></plugin></plugins></build></project>\n''')
        return path

    base = work / "lock-overlay.jar"
    with zipfile.ZipFile(base, "w") as jar:
        for file in jvm.rglob("org/**/*.class"):
            jar.write(file, str(file.relative_to(jvm)))
    before = pom("monitor-before", "ProofMonitorMain", base.name)

    def maven(name, config, goal):
        run(name, [str(args.maven.resolve()), "--offline", "--settings", str(settings),
                   "-f", str(config), "-Dmaven.repo.local=" + str(repository), goal], timeout=180)

    def link(name):
        binary = work / (name + "-test")
        run(name + "-link", ["clang", "-std=c11", "-O2", "-fwrapv", "-fno-strict-aliasing",
                             str(work / "target" / name / "all.c"), "-lm", "-o", str(binary)])
        return str(binary)

    maven("monitor-before-build", before, "process-classes")
    binary = link("monitor-before")
    run("monitor-before-pre", [binary, "pre"], expected="failure",
        marker="Preinterrupted wait did not throw")
    run("monitor-before-waiting", [binary, "waiting"], expected="failure",
        marker="java.lang.IllegalMonitorStateException")
    run("apply-fixed-wait-patch", ["patch", "--batch", "--forward", "-p1",
                                  "--input", str(FIXTURES / "TObject-wait.patch")])
    if digest(target_object) != lock["patchedTObjectSHA256"]:
        raise RuntimeError("Patched TObject digest mismatch")
    maven("patched-java-build", before, "compiler:compile")
    patched = work / "lock-monitor-overlay.jar"
    with zipfile.ZipFile(base) as src, zipfile.ZipFile(patched, "w") as jar:
        for entry in src.infolist():
            jar.writestr(entry, src.read(entry.filename))
        for file in (work / "target/classes/org/teavm/classlib/java/lang").glob("TObject*.class"):
            jar.write(file, str(file.relative_to(work / "target/classes")))
    for name, main_class, marker in [
        ("monitor-patched", "ProofMonitorMain", monitor_marker),
        ("lock-patched", "ProofStampedLockMain", lock_marker),
    ]:
        config = pom(name, main_class, patched.name)
        maven(name + "-build", config, "process-classes")
        binary = link(name)
        for index in range(5):
            run(name + "-positive-" + str(index + 1), [binary], timeout=25, marker=marker)
        run(name + "-negative", [binary, "wrong"], timeout=25, expected="failure",
            marker="Monitor mismatch" if main_class == "ProofMonitorMain" else "Stamped lock mismatch")
    (work / "summary.json").write_text(json.dumps({
        "developmentOnly": True, "production": False, "iosVerified": False,
        "fixtureLockSHA256": digest(FIXTURES / "Reference.lock.json"),
        "patchedOverlaySHA256": digest(patched), "results": results}, indent=2) + "\n")
    print("PASS fixed JDK and actual C lock/monitor regression; logs=" + str(work), flush=True)


if __name__ == "__main__":
    main()
