"""Extract XCTest evidence without relying on UUID-based attachment filenames."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

OUT = Path("ci-out")
RESULT = OUT / "Billstead.xcresult"
EXPORT = OUT / "attachments"
SHOTS = OUT / "screenshots"
NAMES = {
    "en-01-ledger-light", "en-02-editor-pdf", "en-03-paywall", "en-04-settings",
    "en-05-share-card", "en-06-ledger-dark", "zh-Hant-ledger", "ja-ledger", "de-ledger",
}


def xc(*args):
    result = subprocess.run(["xcrun", "xcresulttool", *args, "--path", str(RESULT)],
                            capture_output=True, text=True)
    if result.returncode:
        print(result.stderr)
        return {}
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError:
        return {}


def walk(value):
    if isinstance(value, list):
        for item in value:
            yield from walk(item)
    elif isinstance(value, dict):
        yield value
        for child in value.values():
            yield from walk(child)


def summary():
    stats = xc("get", "test-results", "summary")
    tests = xc("get", "test-results", "tests")
    cases = [(n.get("name", ""), n.get("result", "Unknown")) for n in walk(tests)
             if n.get("nodeType") == "Test Case"]
    if not stats:
        legacy = xc("get", "object", "--legacy", "--format", "json")
        metrics = legacy.get("metrics", {})
        total = int(metrics.get("testsCount", {}).get("_value", 0))
        failed = int(metrics.get("testsFailedCount", {}).get("_value", 0))
        skipped = int(metrics.get("testsSkippedCount", {}).get("_value", 0))
        stats = {"totalTestCount": total, "passedTests": total - failed - skipped,
                 "failedTests": failed, "skippedTests": skipped,
                 "result": "Passed" if total and not failed and not skipped else "Incomplete"}
    lines = ["# Billstead iOS test results", "", "~~~json", json.dumps(stats, indent=2, ensure_ascii=False), "~~~", ""]
    lines += [f"- {name} — {status}" for name, status in sorted(cases)]
    total = int(stats.get("totalTestCount", 0))
    return lines, (total > 0 and stats.get("result") == "Passed" and int(stats.get("passedTests", 0)) == total)


def screenshots():
    if not RESULT.exists():
        return set()
    subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(RESULT),
                    "--output-path", str(EXPORT)], check=True)
    manifest = EXPORT / "manifest.json"
    candidates = [(f, f.name) for f in EXPORT.rglob("*") if f.is_file() and f != manifest]
    if manifest.is_file():
        for record in walk(json.loads(manifest.read_text())):
            if "exportedFileName" in record:
                candidates.append((EXPORT / record["exportedFileName"], json.dumps(record)))
    found = set()
    for file, description in candidates:
        for name in NAMES - found:
            if name not in description or not file.is_file():
                continue
            target = SHOTS / (name + ".png")
            if file.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n":
                shutil.copyfile(file, target)
            else:
                subprocess.run(["sips", "-s", "format", "png", str(file), "--out", str(target)], check=True)
            if target.stat().st_size > 2048:
                found.add(name)
    return found


if __name__ == "__main__":
    SHOTS.mkdir(parents=True, exist_ok=True)
    report, ok = summary()
    try:
        names = screenshots()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        report.append(f"Attachment export failed — {error}")
        names = set()
    report.extend(["", f"Captured {len(names)} of 9 requested screenshots.", *sorted(names)])
    report.extend(f"Missing {name}" for name in sorted(NAMES - names))
    (OUT / "TC-RESULT-ios.md").write_text("\n".join(report) + "\n")
    print("\n".join(report))
    sys.exit(0 if ok and names == NAMES else 1)
