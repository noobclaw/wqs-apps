#!/usr/bin/env python3
"""RecheckLog Android source, localization, icon and final manifest gates."""
import argparse
from pathlib import Path
import re
import struct
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1] / 'android'
APP = ROOT / 'app'
MAIN = APP / 'src/main'
RES = MAIN / 'res'
PACKAGE = 'com.qunsheng.rechecklog'
ANDROID = '{http://schemas.android.com/apk/res/android}'
LANGS = ('', '-b+zh+Hans', '-b+zh+Hant', '-ja', '-ko', '-de', '-fr', '-es', '-pt-rBR', '-it')
errors = []
TRANSPORT = {'android.permission.' + p for p in ('INTERNET', 'ACCESS_NETWORK_STATE', 'WAKE_LOCK')}
TRANSPORT_OWNER = re.compile(
    r'^\[(?:com\.android\.billingclient:billing(?:-ktx)?:9\.2\.1|'
    r'com\.google\.android\.datatransport:transport-[\w-]+:[^\]]+)\]'
)


def check(ok, message):
    if not ok:
        errors.append(message)


def sources():
    texts = []
    for path in ROOT.rglob('*'):
        if not path.is_file() or set(path.relative_to(ROOT).parts) & {'.gradle', 'build', '.idea', '.kotlin'}:
            continue
        content = path.read_bytes().lower()
        for token in ('appleid-1', 'laura', '256btc', 'com.noobclaw', 'github.com',
                      'billing-ktx:7.', 'querypurchasehistoryasync', 'queryskudetailsasync', '$24.99'):
            check(token.encode() not in content, f'{path} contains {token}')
        if path.suffix == '.kt' and MAIN in path.parents:
            texts.append(path.read_text())
    source = '\n'.join(texts)
    gradle = (APP / 'build.gradle.kts').read_text()
    for requirement in ('implementation("com.android.billingclient:billing-ktx:9.2.1")',
                        'debugImplementation("androidx.compose.ui:ui-test-manifest")',
                        'com.google.android.play:review-ktx:', 'compileSdk = 35', 'targetSdk = 35',
                        'minSdk = 26', f'applicationId = "{PACKAGE}"', f'namespace = "{PACKAGE}"'):
        check(requirement in gradle, f'Gradle missing {requirement}')
    check(re.findall(r'billing-ktx:([\w.\-]+)', gradle) == ['9.2.1'], 'Billing version mismatch')
    check('offline.xml' not in gradle and not (APP / 'src/offline.xml').exists(),
          'Do not override the library permission merge')
    for requirement in (PACKAGE + '.pro_yearly', 'ProductType.SUBS', 'enableAutoServiceReconnection()',
                        'enableOneTimeProducts()', 'enablePrepaidPlans()', 'queryProductDetailsAsync',
                        'queryPurchasesAsync', 'productsList', 'subscriptionOfferDetails', 'offerToken', 'formattedPrice',
                        'acknowledgePurchase', 'Handler(Looper.getMainLooper())', 'ReviewManagerFactory',
                        'https://bigpump.cc/privacy/', 'https://play.google.com/about/play-terms/',
                        'PdfRenderer', 'PdfDocument', 'FileProvider', 'ATOMIC_MOVE', 'inSampleSize'):
        check(requirement in source, f'Source missing {requirement}')
    check(re.search(r'override fun onResume\(\)\s*\{[^}]*refreshEntitlements\(\)', source), 'Missing resume refresh')
    check(not re.search(r'ProductType\.INAPP|HttpURLConnection|okhttp3|Retrofit\.Builder', source), 'Unexpected product or network client')
    check(not re.search(r'PdfDocument\(\)\s*\.use\b', source), 'PdfDocument needs explicit close')
    check(not re.search(r'apple\.com/|itunes/|\bEULA\b', source, re.I), 'Unexpected non-Play terms')
    check(not any(glyph in source for glyph in '↶✓⇧▣'), 'Use vector icons in controls')
    for report in MAIN.rglob('Reports.kt'):
        check('.recycle()' not in report.read_text(), 'PDF images must remain valid until the document is written')
    return set(re.findall(r'\bR\.string\.(\w+)', source)) | {'app_name'}


def locales(used):
    paths = [RES / ('values' + suffix) / 'strings.xml' for suffix in LANGS]
    check(set(RES.glob('values*/strings.xml')) == set(paths), 'Expected exactly ten language resources')
    expected = None
    for path in paths:
        if not path.exists():
            continue
        table = {}
        for node in ET.parse(path).findall('string'):
            key = node.attrib['name']
            value = ''.join(node.itertext()).strip()
            check(key not in table and value and not re.search(r'TODO|FIXME|TBD|^@string/|^\[.+\]$', value),
                  f'{path}: invalid or duplicate {key}')
            table[key] = sorted(re.findall(r'%[0-9$]*[dfs]', value))
        if expected is None:
            expected = table
        check(table == expected, f'{path}: resource keys or format mismatch {set(table) ^ set(expected)}')
        check(not used.difference(table), f'{path}: missing {used.difference(table)}')
    print(f'Checked {len(paths)} locales, {len(expected or {})} keys')


def check_origins(report, permissions):
    """AGP records one section per permission, including all contributing manifests."""
    sections = {}
    section = None
    for line in report.read_text().splitlines():
        if line.startswith('uses-permission') and '#' in line:
            section = line.split('#', 1)[1].strip()
            sections.setdefault(section, [])
        elif section and line.startswith(('ADDED from ', 'MERGED from ', 'INJECTED from ', 'REPLACED from ')):
            sections[section].append(line.split(' from ', 1)[1])
        elif line and not line[0].isspace():
            section = None
    for name in permissions & TRANSPORT:
        owners = sections.get(name, [])
        check(owners and all(TRANSPORT_OWNER.match(owner) for owner in owners),
              f'{report}: unverified source for {name}: {owners}')


def manifest(path, merged, report=None):
    root = ET.parse(path).getroot()
    allowed = {'android.permission.CAMERA'}
    if merged:
        check(root.get('package') == PACKAGE, f'{path}: application ID mismatch')
        allowed |= TRANSPORT | {'com.android.vending.BILLING',
                                PACKAGE + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'}
    permissions = {node.get(ANDROID + 'name') for node in root if node.tag.startswith('uses-permission')}
    check(not permissions - allowed, f'{path}: forbidden permissions {permissions - allowed}')
    check('android.permission.CAMERA' in permissions, f'{path}: no camera permission')
    if merged:
        check('com.android.vending.BILLING' in permissions, f'{path}: Billing permission missing')
        if report is not None:
            check_origins(report, permissions)
    optional = {node.get(ANDROID + 'name') for node in root.findall('uses-feature')
                if node.get(ANDROID + 'required') == 'false'}
    check('android.hardware.camera' in optional, f'{path}: camera must be optional')


def icons():
    for name, px in zip(('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi'), (48, 72, 96, 144, 192)):
        for icon, edge in (('ic_launcher', px), ('ic_foreground', px * 108 // 48)):
            path = RES / f'mipmap-{name}/{icon}.png'
            check(path.exists() and struct.unpack('>II', path.read_bytes()[16:24]) == (edge, edge), f'Bad icon {path}')
    check('#121C2A' in (RES / 'values/colors.xml').read_text(), 'Incorrect adaptive background')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--merged-manifests', type=Path, nargs='+', default=[])
    parser.add_argument('--merger-reports', type=Path, nargs='+', default=[],
                        help='Matching AGP reports for permission provenance, in manifest order')
    args = parser.parse_args()
    if args.merger_reports and len(args.merger_reports) != len(args.merged_manifests):
        parser.error('Supply one merger report per merged manifest')
    locales(sources())
    icons()
    manifest(MAIN / 'AndroidManifest.xml', False)
    for i, path in enumerate(args.merged_manifests):
        manifest(path, True, args.merger_reports[i] if args.merger_reports else None)
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        sys.exit(1)
    print(f'PASS Android source and assets, {len(args.merged_manifests)} merged manifests checked')
