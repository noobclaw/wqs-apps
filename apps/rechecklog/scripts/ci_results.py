#!/usr/bin/env python3
"""Export retained XCTest attachments and a real per-test xcresult report."""
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SHOTS = 'walk-light walk-dark recheck handover paywall settings sharecard walk-zh-Hant walk-ja walk-de'.split()


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def screenshots(result, out):
    out.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory() as tmp:
        raw = Path(tmp) / 'attachments'
        subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', result,
                        '--output-path', raw], check=True)
        manifest = json.loads((raw/'manifest.json').read_text())
        for entry in walk(manifest):
            if 'exportedFileName' not in entry:
                continue
            path = raw / entry['exportedFileName']
            title = ' '.join([entry.get('suggestedHumanReadableName') or '', entry.get('name') or '', path.name])
            for name in SHOTS:
                if re.search(r'(?<![a-zA-Z0-9-])'+re.escape(name)+r'(?:\.png|[_ .-]|$)', title):
                    shutil.copyfile(path, out/(name+'.png'))
    for name in SHOTS:
        path = out/(name+'.png')
        if not path.exists() or path.stat().st_size < 10000 or path.read_bytes()[:8] != b'\x89PNG\r\n\x1a\n':
            raise SystemExit(f'Missing or invalid screenshot: {path}')


def main():
    result = Path(sys.argv[1] if len(sys.argv) > 1 else 'RecheckLog.xcresult')
    out = Path(sys.argv[2] if len(sys.argv) > 2 else 'ci-out')
    out.mkdir(exist_ok=True, parents=True)
    tests = json.loads(subprocess.check_output(['xcrun', 'xcresulttool', 'get', 'test-results',
                                                'tests', '--path', result]))
    rows = [(node['name'], node.get('result', 'Unknown')) for node in walk(tests)
            if node.get('nodeType') == 'Test Case']
    report = ['# RecheckLog iOS', '', '| Test | Result |', '|---|---|']
    report.extend(f'| {name} | {status} |' for name, status in rows)
    (out/'TC-RESULT-ios.md').write_text('\n'.join(report)+'\n')
    screenshots(result, out/'screenshots')
    required = {f'TC_{module}_{n:02}' for module, count in
                dict(CAP=5, MEM=2, REC=3, PDF=3, IAP=6, SHR=1, BAK=1, L10N=1, UI=1).items()
                for n in range(1, count+1)}
    missing = {key for key in required if not any(key in name for name, _ in rows)}
    if missing or any(status.lower() != 'passed' for _, status in rows):
        raise SystemExit(f'Not all tests passed. Missing {sorted(missing)}')
    print(f'{len(rows)} tests passed · {len(SHOTS)} full-resolution screenshots')


if __name__ == '__main__':
    main()
