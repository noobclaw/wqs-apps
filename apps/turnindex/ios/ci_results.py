#!/usr/bin/env python3
"""Extract the nine named captures and gate on the actual xcresult summary."""
import json
import shutil
import struct
import subprocess
import sys
from pathlib import Path

expected = """en-01-workbench-light en-02-workbench-dark en-03-speakers-glossary en-04-paywall
en-05-settings en-06-share-card zh-Hant-workbench ja-workbench de-workbench""".split()
out = Path("ci-out")
result = out / "TurnIndex.xcresult"
captures = out / "screenshots"
export = out / "attachments"
captures.mkdir(parents=True, exist_ok=True)
report = ["# TurnIndex iOS test results", ""]
errors = []


def xc(*args):
    return subprocess.check_output(["xcrun", "xcresulttool", *args, "--path", str(result)], text=True)


def attachments(data):
    if isinstance(data, list):
        for item in data:
            yield from attachments(item)
    elif isinstance(data, dict):
        if "exportedFileName" in data:
            yield data
        else:
            for item in data.values():
                yield from attachments(item)


def tests(data):
    for item in data:
        if item.get("nodeType") == "Test Case":
            yield item
        yield from tests(item.get("children", []))


def extract():
    if export.exists():
        shutil.rmtree(export)
    xc("export", "attachments", "--output-path", str(export))
    manifest = json.loads((export / "manifest.json").read_text())
    for item in attachments(manifest):
        path = export / item["exportedFileName"]
        name = next((s for s in expected if s in json.dumps(item)), None)
        if name is None:
            continue
        dest = captures / (name + ".png")
        if path.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"):
            shutil.copyfile(path, dest)
        else:
            subprocess.run(["sips", "-s", "format", "png", str(path), "--out", str(dest)], check=True)
        data = dest.read_bytes()
        width, height = struct.unpack(">II", data[16:24])
        if width < 750 or height <= width or b"IEND" not in data[-16:]:
            raise ValueError(f"{name} invalid portrait capture")
        found.add(name)


found = set()
try:
    summary = json.loads(xc("get", "test-results", "summary"))
    report.extend([f"Result **{summary['result']}**", "", f"Passed {summary.get('passedTests',0)} / {summary.get('totalTestCount',0)}", ""])
    if (summary["result"] != "Passed" or not summary.get("passedTests") or
            summary.get("failedTests") or summary.get("skippedTests")):
        errors.append("Incomplete or failed tests")
    for failure in summary.get("testFailures", []):
        report.append("- " + failure.get("failureText", str(failure)))
    tree = json.loads(xc("get", "test-results", "tests"))
    cases = list(tests(tree["testNodes"]))
    for code in "TRN SPK GLS EXP IAP SHR L10N REV ISO".split():
        if not any(code+"_01" in case["name"] for case in cases):
            errors.append("Missing test for TC-"+code+"-01")
    for item in cases:
        report.append(f"- {item['name']} — {item.get('result', 'unknown')}")
except Exception as exc:
    errors.append(str(exc))
try:
    extract()
except Exception as exc:
    errors.append(str(exc))
report.extend(["", "## Screenshots", ""])
for name in expected:
    report.append(f"- [{'x' if name in found else ' '}] {name}")
    if name not in found:
        errors.append("Missing " + name)
report.extend(["", *errors])
(out / "TC-RESULT-ios.md").write_text("\n".join(report) + "\n")
print("\n".join(report))
sys.exit(int(bool(errors)))
