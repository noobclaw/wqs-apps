"""Run from ios after xcodebuild test."""
import json
from pathlib import Path
import shutil
import subprocess

out=Path("ci-out")
result=out/"TileGrid.xcresult"
assets=out/"attachments"
shots=out/"screenshots"
shots.mkdir(exist_ok=True)
tool=["xcrun","xcresulttool"]
summary=json.loads(subprocess.check_output(tool+["get","test-results","summary","--path",str(result)]))
(out/"TC-RESULT-ios.md").write_text(f"# Tile Calculator: TileGrid\n\n{summary['passedTests']} passed, {summary['failedTests']} failed\n")
subprocess.run(tool+["export","attachments","--path",str(result),"--output-path",str(assets)],check=True)
required="layout-light layout-dark materials projects settings paywall share dimensions layout-zh-Hant layout-ja layout-de settings-zh-Hant settings-ja settings-de layout-de-2.0x-large".split()
for case in json.loads((assets/"manifest.json").read_text()):
    for item in case["attachments"]:
        name=item.get("suggestedHumanReadableName","") or item.get("name","")
        path=assets/item["exportedFileName"]
        for key in sorted(required,key=len,reverse=True):
            if name.startswith(key) and path.is_file():
                shutil.copyfile(path,shots/(key+path.suffix))
                break
missing=[k for k in required if not list(shots.glob(k+".*"))]
assert not missing,missing
assert summary["passedTests"]>=10 and not summary["failedTests"] and not summary["skippedTests"]
