#!/usr/bin/env python3
"""Offline checks shared by iPhone CI and the release workflow."""
import json
import re
import subprocess
from pathlib import Path

APP = Path(__file__).resolve().parents[1]
IOS = APP / 'ios'
SOURCE = IOS / 'RecheckLog'
LANGS = 'en zh-Hans zh-Hant ja ko de fr es pt-BR it'.split()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def strings(lang, name):
    path = SOURCE / (lang + '.lproj') / (name + '.strings')
    result = {}
    for number, line in enumerate(path.read_text().splitlines(), 1):
        match = re.fullmatch(r'"(\w+)" = (".*");', line)
        require(match, f'{path}:{number} invalid strings entry')
        key, value = match.groups()
        value = json.loads(value)
        require(key not in result and value.strip() and value != key and
                not re.search(r'\b(?:TODO|FIXME|TBD|PLACEHOLDER)\b', value),
                f'{path}:{number} invalid or duplicate {key}')
        result[key] = value
    require(result, f'{path} empty')
    return result


def main():
    subprocess.run(['cmp', APP / 'design/icon-option-a.png',
                    SOURCE / 'Assets.xcassets/AppIcon.appiconset/AppIcon.png'], check=True)
    require({p.stem for p in SOURCE.glob('*.lproj')} == set(LANGS), 'Unexpected language folders')
    for table in ('Localizable', 'InfoPlist'):
        base = strings('en', table)
        for lang in LANGS:
            values = strings(lang, table)
            require(base.keys() == values.keys(), f'{lang} {table} mismatch {base.keys() ^ values.keys()}')
            require(lang == 'en' or values != base, f'{lang} untranslated {table}')
        print(f'{table} OK · {len(base)} keys × 10 languages')
    swift = []
    for path in IOS.rglob('*'):
        if not path.is_file() or any(part in {'.checks','DerivedData','build','ci-out'} for part in path.parts):
            continue
        if path.suffix in ('.png','.jpg','.xcuserstate'):
            continue
        value = path.read_text(errors='ignore')
        require(not re.search(r'AppleID-1|laura|256btc|com\.noobclaw|github\.com', value),
                f'{path} forbidden identifier')
        if path.suffix == '.swift':
            require(not re.search(r'\$\s*24[.,]99', value), f'{path} fixed subscription price')
            if SOURCE in path.parents:
                swift.append(value)
    code = '\n'.join(swift)
    keys = set(re.findall(r'\b(?:t|row|options|stamp|values)\("([a-zA-Z]+)"', code))
    keys.update(re.findall(r'"@([a-zA-Z]+)"', code))
    keys.update('walk recheck handover open reopened verified pin arrow circle active free draft many pending '
                'noneFound activate archive archived subscribe manage unlimited fullPDF cross zip'.split())
    missing = keys - strings('en', 'Localizable').keys()
    require(not missing, f'Missing text for {missing}')
    for token in ('https://bigpump.cc/privacy/', 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/',
                  'com.qunsheng.rechecklog.pro_yearly', 'displayPrice', 'Transaction.updates',
                  'AppStore.showManageSubscriptions', 'UIApplication.openSettingsURLString'):
        require(token in code, f'Missing {token}')
    spec = (IOS / 'project.yml').read_text()
    for token in ('PRODUCT_BUNDLE_IDENTIFIER: com.qunsheng.rechecklog\n','TARGETED_DEVICE_FAMILY: "1"',
                  'SWIFT_VERSION: "5.0"', 'ITSAppUsesNonExemptEncryption: false',
                  'UISupportedInterfaceOrientations: ["UIInterfaceOrientationPortrait"]'):
        require(token in spec, f'Invalid project setting {token}')
    print('PASS · icon byte parity, Swift identifiers, live pricing, legal links and project settings')


if __name__ == '__main__':
    main()
