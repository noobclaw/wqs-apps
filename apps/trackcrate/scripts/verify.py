#!/usr/bin/env python3
"""Platform-independent preflight. No dependencies or network access."""
import json
import plistlib
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(__file__).resolve().parents[1]
ios = root / 'ios/TrackCrate'
android = root / 'android/app/src/main'
res = android / 'res'
app_id = 'com.qunsheng.trackcrate'
languages = 'en zh-Hant zh-Hans ja ko de fr es pt-BR it'.split()
qualifiers = ['', '-b+zh+Hant', '-b+zh+Hans', '-ja', '-ko', '-de', '-fr', '-es', '-pt-rBR', '-it']


def png(path, side):
    data = path.read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n' and b'IEND' in data[-12:], path
    assert struct.unpack_from('>II', data, 16) == (side, side), path
    return data


icon = png(root / 'design/icon-option-a.png', 1024)
assert icon == png(ios / 'Assets.xcassets/AppIcon.appiconset/AppIcon.png', 1024)
assert png(ios / 'jack_hero.png', 600) == png(android / 'assets/jack_hero.png', 600)
for suffix, size in zip('mdpi hdpi xhdpi xxhdpi xxxhdpi'.split(), (48, 72, 96, 144, 192)):
    for layer in ('', '_round', '_foreground', '_background', '_monochrome'):
        png(res / ('mipmap-' + suffix) / ('ic_launcher' + layer + '.png'),
            size if layer in ('', '_round') else size * 9 // 4)
for version in (26, 33):
    for name in ('ic_launcher', 'ic_launcher_round'):
        xml = ET.parse(res / f'mipmap-anydpi-v{version}/{name}.xml')
        for tag in ['foreground', 'background'] + (['monochrome'] if version == 33 else []):
            assert xml.find(tag) is not None
print('Locked icon, 25 launcher PNGs and shared hero OK')

font = (ios / 'PlusJakartaSans-SemiBold.ttf').read_bytes()
assert font == (res / 'font/plus_jakarta_sans_semibold.ttf').read_bytes()
assert sum(x[0] for x in struct.iter_unpack('>I', font)) % 2**32 == 0xb1b0afba
count = struct.unpack_from('>H', font, 4)[0]
tables = {key: font[offset:offset + size] for key, _, offset, size in
          struct.iter_unpack('>4sIII', font[12:12 + count * 16])}
glyphs = struct.unpack_from('>H', tables[b'maxp'], 4)[0]
assert b'fvar' not in tables and b'glyf' in tables and glyphs > 400
names = tables[b'name']
_, count, off = struct.unpack_from('>HHH', names)
records = {}
for platform, _, _, key, length, pos in struct.iter_unpack('>6H', names[6:6 + count * 12]):
    value = names[off + pos:off + pos + length].decode('utf-16be' if platform in (0, 3) else 'macroman')
    assert 'github.com' not in value.lower()
    records[key] = value
assert records[6] == 'PlusJakartaSans-SemiBold'
license_text = (ios / 'OFL.txt').read_text()
assert license_text == (android / 'assets/OFL.txt').read_text()
assert records[0] in license_text and 'SIL OPEN FONT LICENSE Version 1.1' in license_text
assert 'github.com' not in license_text.lower()
print(records[6], glyphs, 'glyphs, static, OFL OK')


def boxes(data, start=0):
    while start < len(data):
        length, name = struct.unpack_from('>I4s', data, start)
        assert length >= 8 and start + length <= len(data)
        yield name, data[start+8:start+length]
        start += length


def field(data, offset):
    return struct.unpack_from('>I', data, offset)[0]


for i in range(3):
    file = f'sample{i}.mp4'
    data = (ios / file).read_bytes()
    assert 40000 <= len(data) <= 92160 and data == (android / 'assets' / file).read_bytes()
    top = dict(boxes(data))
    assert b'isom' in top[b'ftyp']
    kinds = []
    for name, track in boxes(top[b'moov']):
        if name != b'trak':
            continue
        media = dict(boxes(dict(boxes(track))[b'mdia']))
        header = media[b'mdhd']
        duration = field(header, 16) / field(header, 12)
        assert 1.9 < duration < 3.1
        table = dict(boxes(dict(boxes(media[b'minf']))[b'stbl']))
        sample = table[b'stsd']
        codec = sample[12:16]
        kinds.append(codec)
        if codec == b'avc1':
            assert b'avcC' in sample
        else:
            assert codec == b'mp4a' and b'esds' in sample
            assert field(sample, 40) >> 16 in (44100, 48000)
        sizes = table[b'stsz']
        assert field(sizes, 8) >= 10 and field(sizes, 8)*4 == len(sizes)-12
        start = field(table[b'stco'], 8)
        assert start + sum(x[0] for x in struct.iter_unpack('>I', sizes[12:])) <= len(data)
    assert kinds == [b'avc1', b'mp4a'] + ([b'mp4a'] if i == 0 else [])
    print(file, len(data), kinds)

keys = None
for language, suffix in zip(languages, qualifiers):
    table = (ios / (language + '.lproj') / 'Localizable.strings').read_text()
    entries = re.findall(r'^"([^"]+)" = "([^"]+)";$', table, re.M)
    strings = ET.parse(res / ('values' + suffix) / 'strings.xml').findall('string')
    other = {node.attrib['name']: node.text for node in strings}
    assert len(strings) == len(entries) == len(other) and dict(entries) == other, language
    assert all(value.strip() for value in other.values())
    if keys is None:
        keys = set(other)
    assert set(other) == keys
print('10 locales,', len(keys), 'identical keys and nonempty values')

manifest = (android / 'AndroidManifest.xml').read_text()
ns = '{http://schemas.android.com/apk/res/android}'
perms = [t.get(ns+'name') for t in ET.fromstring(manifest) if t.tag.startswith('uses-permission')]
assert perms == ['com.android.vending.BILLING'] and 'INTERNET' not in manifest
plist = plistlib.loads((ios / 'Info.plist').read_bytes())
assert plist['UIAppFonts'] == ['PlusJakartaSans-SemiBold.ttf']
assert plist['ITSAppUsesNonExemptEncryption'] is False
assert plist['UISupportedInterfaceOrientations'] == ['UIInterfaceOrientationPortrait']
assert not any(k.startswith('NSPhotoLibrary') for k in plist)
project = (root / 'ios/project.yml').read_text()
assert 'TARGETED_DEVICE_FAMILY: "1"' in project and 'APP_STORE_ID: "6852426009"' in project
assert 'PRODUCT_BUNDLE_IDENTIFIER: '+app_id in project
assert f'applicationId = "{app_id}"' in (root / 'android/app/build.gradle.kts').read_text()
product = json.loads((root / 'ios/TrackCrateTests/TrackCrate.storekit').read_text())['products'][0]
assert product['type'] == 'NonConsumable' and product['displayPrice'] == '9.99'
assert product['productID'] == app_id + '.pro_unlock'
for folder, pattern in ((ios, '*.swift'), (android, '*.kt')):
    source = '\n'.join(p.read_text() for p in folder.rglob(pattern))
    for required in ('https://bigpump.cc/privacy/', 'mailto:lineascription@gmail.com', product['productID'], 'BitratePayloadMeter'):
        assert required in source, required
    assert not re.search(r'URLSession|NSURLConnection|HttpURLConnection|OkHttp|Retrofit|Socket\s*\(|java\.net\.|\bpow\s*\(|github\.com', source, re.I)
    assert 'Image("jack_hero")' not in source
    if pattern == '*.kt':
        assert set(re.findall(r'R\.string\.(\w+)', source)) <= keys
        assert '.clipToBounds()' in source
    else:
        assert '.clipped()' in source and 'id6852426009?action=write-review' in source
print('Identity, store, privacy, API isolation OK')

# ISO B.7 pair words carry a leading sentinel bit. Validate both encoders
# against the same prefix-tree invariants before platform compilation.
swift = (ios / 'LayerIII.swift').read_text()
kotlin = (android / 'java/com/qunsheng/trackcrate/LayerIII.kt').read_text()
for table, dimension in [(1, 2), (5, 4), (10, 8), (16, 16), (24, 16)]:
    def words(source):
        data = re.search(rf'\bh{table} = (?:intArrayOf\(|\[)([0-9,\s]+)', source)
        assert data, table
        return [int(x) for x in data.group(1).split(',')]
    values = words(swift)
    assert values == words(kotlin) and len(values) == dimension**2
    codes = sorted(bin(v)[3:] for v in values)
    assert not any(b.startswith(a) for a, b in zip(codes, codes[1:]))
    assert sum(2**-len(code) for code in codes) == 1
print('Layer III Huffman tables match, all five prefix trees complete')
