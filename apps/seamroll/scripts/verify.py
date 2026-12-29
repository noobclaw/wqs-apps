#!/usr/bin/env python3
"""Portable resource, identity, and offline release checks. No third-party dependencies."""
import json
import plistlib
import re
import struct
import zlib
from pathlib import Path
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
ios = root / "ios/SeamRoll"
android = root / "android/app/src/main"
workflows = root.parents[1] / ".github/workflows"
app = "com.qunsheng.seamroll"
sku = app + ".pro_unlock"
languages = "en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
variants = ["", "-b+zh+Hant", "-b+zh+Hans", "-ja", "-ko", "-de", "-fr", "-es", "-pt-rBR", "-it"]


def strings(path):
    rows = re.findall(r'^"([^"]+)" = "([^"]+)";$', path.read_text(), re.M)
    assert len(rows) == len(dict(rows)) == len(path.read_text().splitlines()), path
    return dict(rows)


def png(path, size):
    with path.open("rb") as file:
        assert file.read(8) == b"\x89PNG\r\n\x1a\n", path
        compressed = []
        while True:
            length, tag = struct.unpack(">I4s", file.read(8))
            data = file.read(length)
            assert zlib.crc32(tag + data) == int.from_bytes(file.read(4), "big"), path
            if tag == b"IHDR":
                assert struct.unpack(">II", data[:8]) == size, path
            if tag == b"IDAT":
                compressed.append(data)
            if tag == b"IEND":
                break
        assert len(zlib.decompress(b"".join(compressed))) > size[0]*size[1], path


base = strings(ios / "en.lproj/Localizable.strings")
assert len(base) >= 70
permissions = set()
for tag, suffix in zip(languages, variants):
    folder = ios / (tag + ".lproj")
    values = strings(folder / "Localizable.strings")
    assert values.keys() == base.keys(), (tag, values.keys() ^ base.keys())
    if tag != "en":
        assert sum(values[k] != base[k] for k in base) >= len(base)*.8, tag
    info = strings(folder / "InfoPlist.strings")
    assert info["CFBundleDisplayName"] == "SeamRoll"
    permissions.add(info["NSPhotoLibraryAddUsageDescription"])
    table = ET.parse(android / "res" / ("values" + suffix) / "strings.xml").getroot()
    entries = {item.get("name"): item.text for item in table}
    expected = {"sr_" + k.lower(): v for k,v in values.items()}
    assert entries == expected and len(table) == len(base), (tag, entries.items() ^ expected.items())
assert len(permissions) == 10
print(f"10 locales × {len(base)} keys in both targets, localized add-only descriptions OK")

icon = ios / "Assets.xcassets/AppIcon.appiconset/AppIcon.png"
assert icon.read_bytes() == (root / "design/icon-option-a.png").read_bytes()
png(icon, (1024,1024))
for density, scale in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"], [1,1.5,2,3,4]):
    for variant in ("","_round","_foreground","_background","_monochrome"):
        n = int((48 if variant in ("","_round") else 108)*scale)
        png(android / "res" / ("mipmap-"+density) / ("ic_launcher"+variant+".png"), (n,n))
for api in (26,33):
    for suffix in ("","_round"):
        tree = ET.parse(android / f"res/mipmap-anydpi-v{api}/ic_launcher{suffix}.xml")
        assert (tree.find("monochrome") is not None) == (api == 33)
for name in ("chat","log","wide"):
    count = 3 if name == "wide" else 4
    for index in range(count):
        png(root / f"shared/{name}{index}.png", (1230,720) if count == 3 else (720,1230))
png(root / "shared/hero.png", (1080,1200))
print("Locked icon, 25 launcher PNGs, adaptive layers and 11 shared frames OK")

plist = plistlib.loads((ios / "Info.plist").read_bytes())
assert plist["ITSAppUsesNonExemptEncryption"] is False
assert "NSPhotoLibraryUsageDescription" not in plist and plist["NSPhotoLibraryAddUsageDescription"]
assert plist["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationPortrait"]
assert plist["CFBundleLocalizations"] == languages
assert plist["CFBundleDisplayName"] == "SeamRoll"
assert not plistlib.loads((ios / "PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"]
project = (root / "ios/project.yml").read_text()
for required in ['TARGETED_DEVICE_FAMILY: "1"', 'APP_STORE_ID: "6853164262"', '32LC7XDUPD', 'PRODUCT_BUNDLE_IDENTIFIER: '+app]:
    assert required in project, required
products = json.loads((root / "ios/SeamRollTests/SeamRoll.storekit").read_text())["products"]
assert len(products)==1 and products[0]["type"]=="NonConsumable" and products[0]["productID"]==sku
assert products[0]["displayPrice"] == "9"+"."+"99"
gradle = (root / "android/app/build.gradle.kts").read_text()
assert f'applicationId = "{app}"' in gradle and "prepareRobolectricSdks" in gradle
manifest = ET.parse(android / "AndroidManifest.xml")
a = "{http://schemas.android.com/apk/res/android}"
assert [x.get(a+"name") for x in manifest.findall("uses-permission")] == ["com.android.vending.BILLING"]
overlay = ET.parse(root / "android/app/src/offline.xml")
assert any(x.get("{http://schemas.android.com/tools}node") == "removeAll" for x in overlay.findall("uses-permission"))
assert 'manifest.srcFile("src/offline.xml")' in gradle
application = manifest.find("application")
assert all(application.get(a+k)=="false" for k in ["usesCleartextTraffic","allowBackup"])
assert application.find("activity").get(a+"screenOrientation")=="portrait"
for folder, ext in ((ios,"*.swift"),(android,"*.kt")):
    source = "\n".join(path.read_text() for path in folder.rglob(ext))
    forbidden = ["URL"+"Session","NSURL"+"Connection","HttpURL"+"Connection","Ok"+"Http","Retro"+"fit","Sock"+"et","java."+"net.","9."+"99"]
    assert not any(item in source for item in forbidden), folder
    for literal in [sku,"https://bigpump.cc/privacy/","lineascription@gmail.com","displayPrice"]:
        assert literal in source, literal
    keys = set(re.findall(r'\bt\("([A-Za-z]+)"\)',source))
    assert keys <= base.keys(), keys-base.keys()
    assert not set(re.findall(r'com\.qunsheng\.([a-z]+)',source))-{"seamroll"}
flight = (workflows / "seamroll-testflight.yml").read_text()
for token in ["grep -Fq 'UPLOAD SUCCEEDED' upload.log","APP_STORE_ID=6853164262",app,"icon-option-a.png"]:
    assert token in flight
for platform in ["android","ios"]:
    assert "scripts/verify.py" in (workflows / f"seamroll-{platform}-ci.yml").read_text()
print("Identity, product configuration, privacy and source isolation OK")
