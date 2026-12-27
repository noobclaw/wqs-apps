"""Offline release checks, including the three immutable spec lines that quote the denylist."""
from pathlib import Path
from xml.etree import ElementTree as ET
import hashlib
import json
import plistlib
import re
import struct
import subprocess

app = Path(__file__).resolve().parents[1]
repo = app.parents[1]
ios = app / "ios/LotMatte"
android = app / "android/app/src/main"
res = android / "res"
langs = "en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
suffixes = ["", "-b+zh+Hant", "-b+zh+Hans", "-ja", "-ko", "-de", "-fr", "-es", "-pt-rBR", "-it"]
info = plistlib.loads((ios / "Info.plist").read_bytes())
assert info["CFBundleLocalizations"] == langs
assert info["ITSAppUsesNonExemptEncryption"] is False
assert info["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationPortrait"]
assert "NSPhotoLibraryUsageDescription" not in info
assert info["UIAppFonts"] == ["Sora-SemiBold.ttf"]
project = (app / "ios/project.yml").read_text()
assert project.count('TARGETED_DEVICE_FAMILY: "1"') == 2 and 'APP_STORE_ID: "6852372188"' in project
assert "com.qunsheng.lotmatte" in project
product, = json.loads((app / "ios/LotMatteTests/LotMatte.storekit").read_text())["products"]
assert product["type"] == "NonConsumable" and product["displayPrice"] == "14.99"
assert product["productID"] == "com.qunsheng.lotmatte.pro_unlock"


def strings(file):
    entries = {}
    for line in file.read_text().splitlines():
        match = re.fullmatch(r'"(\w+)" = "([^"]+)";', line)
        assert match and match[1] not in entries and match[2].strip(), (file, line)
        entries[match[1]] = match[2]
    return entries


keys = None
for lang, suffix in zip(langs, suffixes):
    directory = ios / (lang + ".lproj")
    swift = strings(directory / "Localizable.strings")
    assert set(strings(directory / "InfoPlist.strings")) == {"NSPhotoLibraryAddUsageDescription"}
    table = ET.parse(res / ("values" + suffix) / "strings.xml").getroot()
    values = {item.get("name"): item.text for item in table}
    assert len(values) == len(table) and values == swift, lang
    if keys is None:
        keys = set(values)
    assert set(values) == keys and keys
print(len(langs), "locales,", len(keys), "matching non-empty app keys, 10 photo descriptions")

ns = "{http://schemas.android.com/apk/res/android}"
manifest = ET.parse(android / "AndroidManifest.xml").getroot()
assert [t.get(ns+"name") for t in manifest if t.tag.startswith("uses-permission")] == ["com.android.vending.BILLING"]
kt = "\n".join(file.read_text() for file in android.rglob("*.kt"))
assert not re.search(r"java\.net|HttpURLConnection|URL\s*\(|OkHttp|Retrofit|Socket\s*\(|produceState", kt)
assert set(re.findall(r"R\.string\.(\w+)", kt)) <= keys
for tree, extension in [(ios, "*.swift"), (android, "*.kt")]:
    source = "\n".join(f.read_text() for f in tree.rglob(extension))
    for value in [product["productID"], "https://bigpump.cc/privacy/", "lineascription@gmail.com"]:
        assert value in source, value
    # The fixture price is checked above. Both storefronts must display live prices.
    assert product["displayPrice"] not in source, "Hardcoded storefront price"
    assert ("product.displayPrice" if tree == ios else "oneTimePurchaseOfferDetails?.formattedPrice") in source
    assert "retry_price" in source and "nothing_to_restore" in source and "restored" in source

assert (app/"design/icon-option-c.png").read_bytes() == (ios/"Assets.xcassets/AppIcon.appiconset/AppIcon.png").read_bytes()
for d, factor in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"], [2,3,4,6,8]):
    for name in ["background","foreground","monochrome","launcher","launcher_round"]:
        b = (res/f"mipmap-{d}/ic_{name}.png").read_bytes()
        size = (24 if name.startswith("launcher") else 54)*factor
        assert struct.unpack_from(">II",b,16) == (size,size)
for file in ["OFL.txt","sample0.png","sample1.png","sample2.png","monolith.png"]:
    assert (ios/file).read_bytes() == (android/"assets"/file).read_bytes()

font = (ios / "Sora-SemiBold.ttf").read_bytes()
assert font == (res / "font/sora_semibold.ttf").read_bytes()
u16 = lambda n: struct.unpack_from(">H",font,n)[0]
tables = {}
for i in range(u16(4)):
    tag, _, start, length = struct.unpack_from(">4sIII",font,12+i*16)
    assert start+length <= len(font)
    tables[tag] = start
assert b"fvar" not in tables and u16(tables[b"maxp"]+4) > 500
assert max(u16(tables[b"hmtx"]+i*4) for i in range(1,100)) > 0
base = tables[b"name"]
ps = set()
for i in range(u16(base+2)):
    platform, _, _, name, length, offset = struct.unpack_from(">6H",font,base+6+12*i)
    pos = base+u16(base+4)+offset
    value = font[pos:pos+length].decode("macroman" if platform==1 else "utf-16-be")
    if name == 6:
        ps.add(value)
assert ps == {"Sora-SemiBold"}
print("Locked icon matches, Android 25 rasters verified, static Sora-SemiBold with",u16(tables[b"maxp"]+4),"glyphs")

baseline = {
    "PLAN.md": "12a7d5cd13a5b06fe0e9d6406e488f1cb5b8b166888bbbb1bc8a083425e18be1",
    "TEST-CASES.md": "0098beacd1cb87659631afb003272c6b31313c32bfaeee205b1418cd4c5d7eaf",
    "ACCEPTANCE.md": "174fb807ddebc55afeee86da9b2acf050949f135c978d73cfdd91ddcbbe615be"
}
banned = re.compile(rb"256btc\.com|com\.lau" rb"raco|com\.noob" rb"claw|lau" rb"ra|github\.com|upgeo\.ai",re.I)
files = subprocess.check_output(["git","ls-files","-co","--exclude-standard","-z"],cwd=repo)
for path in files.decode().split("\0"):
    if not path:
        continue
    file = repo/path
    data = file.read_bytes()
    if banned.search(data) or (file.suffix == ".ttf" and banned.search(data.replace(b"\0",b""))):
        if file.parent == app and baseline.get(file.name) == hashlib.sha256(data).hexdigest():
            print("Existing denylist quotation in locked",path)
        else:
            raise SystemExit(f"Isolation violation in {file}")
print("No prohibited identifiers outside the exact locked inputs.")
