from pathlib import Path
from xml.etree import ElementTree as ET
import hashlib
import json
import plistlib
import re
import struct
import wave

app = Path(__file__).resolve().parents[1]
repo = app.parents[1]
ios = app / "ios/TurnIndex"
android = app / "android/app/src/main"
res = android / "res"
langs = "en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
suffixes = ["", "-b+zh+Hant", "-b+zh+Hans", "-ja", "-ko", "-de", "-fr", "-es", "-pt-rBR", "-it"]
info = plistlib.loads((ios / "Info.plist").read_bytes())
assert info["CFBundleLocalizations"] == langs
assert info["ITSAppUsesNonExemptEncryption"] is False
assert info["UISupportedInterfaceOrientations"] == ["UIInterfaceOrientationPortrait"]
assert "NSPhotoLibraryUsageDescription" not in info
assert info["UIAppFonts"] == ["SpaceGrotesk-SemiBold.ttf"]
project = (app / "ios/project.yml").read_text()
assert project.count('TARGETED_DEVICE_FAMILY: "1"') == 2 and 'APP_STORE_ID: "6852425791"' in project
assert "com.qunsheng.turnindex" in project
product, = json.loads((app / "ios/TurnIndexTests/TurnIndex.storekit").read_text())["products"]
assert product["type"] == "NonConsumable" and product["displayPrice"] == "19.99"
assert product["productID"] == "com.qunsheng.turnindex.pro_unlock"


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
    assert set(strings(directory / "InfoPlist.strings")) == {"NSSpeechRecognitionUsageDescription"}
    table = ET.parse(res / ("values" + suffix) / "strings.xml").getroot()
    values = {item.get("name"): item.text for item in table}
    assert len(values) == len(table) and values == swift, lang
    if keys is None:
        keys = set(values)
    assert set(values) == keys and keys
print(len(langs), "locales,", len(keys), "matching non-empty app keys, 10 speech descriptions")

ns = "{http://schemas.android.com/apk/res/android}"
manifest = ET.parse(android / "AndroidManifest.xml").getroot()
assert [t.get(ns+"name") for t in manifest if t.tag.startswith("uses-permission")] == ["com.android.vending.BILLING"]
kt = "\n".join(file.read_text() for file in android.rglob("*.kt"))
assert not re.search(r"java\.net|HttpURLConnection|URL\s*\(|OkHttp|Retrofit|Socket\s*\(", kt)
assert set(re.findall(r"R\.string\.(\w+)", kt)) <= keys
sw = "\n".join(file.read_text() for file in ios.glob("*.swift"))
assert "INTERNET" not in (android/"AndroidManifest.xml").read_text()
assert not re.search(r"URLSession|URLRequest|NSURLConnection|\bpow\s*\(|Image\(\"dial_hero\"",sw)
assert not re.search(r"github\.com",sw+kt,re.I)
for source in (sw,kt):
    for literal in ("https://bigpump.cc/privacy/","mailto:lineascription@gmail.com",product["productID"],"SpeakerTimelineBar"):
        assert literal in source,literal
assert "com.qunsheng.turnindex" in (app/"android/app/build.gradle.kts").read_text()
assert "6852425791?action=write-review" in sw and "requestReviewFlow" in kt
assert "requiresOnDeviceRecognition = true" in sw and ".clipped()" in sw and ".clipToBounds()" in kt
for path in res.rglob("*.xml"):
    ET.parse(path)

def shared(name, other=None):
    data=(ios/name).read_bytes()
    assert data and data==(other or android/"assets"/name).read_bytes(),name
    return data

# Static Google Fonts build distributed by Expo, blob e05b9673a5d90170512a8f338ae33bf36e335082.
font=shared("SpaceGrotesk-SemiBold.ttf",res/"font/space_grotesk_semibold.ttf")
license=shared("OFL.txt")
assert b"Copyright 2020 The Space Grotesk Project Authors" in license and b"SIL OPEN FONT LICENSE Version 1.1" in license
assert b"github.com" not in license and b"github.com" not in font.replace(b"\x00",b"")
assert sum(x[0] for x in struct.iter_unpack(">I",font)) & 0xffffffff == 0xb1b0afba
tables={}
for j in range(struct.unpack_from(">H",font,4)[0]):
    tag,crc,start,n=struct.unpack_from(">4sIII",font,12+16*j)
    tables[tag]=font[start:start+n]
assert b"fvar" not in tables
glyphs=struct.unpack_from(">H",tables[b"maxp"],4)[0]
assert glyphs>400 and struct.unpack_from(">H",tables[b"OS/2"],4)[0]==600
name=tables[b"name"]
_,count,base=struct.unpack_from(">HHH",name)
names={}
for j in range(count):
    platform,_,_,key,n,offset=struct.unpack_from(">6H",name,6+12*j)
    assert base+offset+n<=len(name)
    names[key]=name[base+offset:base+offset+n].decode("utf-16-be" if platform in (0,3) else "mac_roman")
assert names[6]=="SpaceGrotesk-SemiBold" and "Copyright" in names[0]
print(names[6],glyphs,"glyphs, static OFL 1.1")

def png(data,n):
    assert data.startswith(b"\x89PNG\r\n\x1a\n") and struct.unpack_from(">II",data,16)==(n,n) and b"IEND" in data[-16:]
png(shared("Assets.xcassets/AppIcon.appiconset/AppIcon.png",app/"design/icon-option-a.png"),1024)
png(shared("dial_hero.png"),600)
for density,scale in zip("mdpi hdpi xhdpi xxhdpi xxxhdpi".split(),[2,3,4,6,8]):
    for suffix in ("","_round","_foreground","_background","_monochrome"):
        png((res/("mipmap-"+density)/("ic_launcher"+suffix+".png")).read_bytes(),(24 if suffix in ("","_round") else 54)*scale)
items=json.loads(shared("samples.json"))
assert len(items)==3
digests=set()
for i,p in enumerate(items):
    audio="sample%d.wav"%i
    digests.add(hashlib.sha256(shared(audio)).digest())
    with wave.open(str(ios/audio)) as w:
        assert (w.getnchannels(),w.getsampwidth(),w.getframerate())==(1,2,16000)
        assert 48000<=w.getnframes()==p["frames"]==p["cursor"]<=64000
        assert p["audio"]==audio and len(p["turns"])>=3 and len(set(p["wave"]))>10
assert len(digests)==3
print("Locked icon, 25 launcher rasters, 600px hero, 3 shared PCM projects and platform identities verified")

overlay=ET.parse(app/"android/app/src/offline/merge.xml").getroot()
removed={node.get(ns+"name") for node in overlay if node.get("{http://schemas.android.com/tools}node")=="remove"}
assert removed=={"android.permission.INTERNET","android.permission.ACCESS_NETWORK_STATE"}
for src in (sw,kt,project,(app/"android/app/build.gradle.kts").read_text()):
    assert not re.search(r"com\.qunsheng\.(?!turnindex\b)",src)
flows=repo/".github/workflows"
flight=(flows/"turnindex-testflight.yml").read_text()
for snippet in ('bundle = "com.qunsheng.turnindex"','name = "TurnIndex_AppStore"','APPLE_TEAM_ID: 32LC7XDUPD',
                'APP_STORE_ID: "6852425791"','BUILD=$((100 + GITHUB_RUN_NUMBER))',"grep -Fq 'UPLOAD SUCCEEDED' upload.log"):
    assert snippet in flight,snippet
shots=(flows/"turnindex-android-ci.yml").read_text().split("for shot in ")[1].split(";")[0].split()
assert len(set(shots))==12 and {"speakers","export","settings-de-2.0x-large","workbench-de-2.0x-large"}<=set(shots)
results=(app/"ios/ci_results.py").read_text()
assert len(set(results.split('expected = """')[1].split('"""')[0].split()))==9
print("Workflow gates cover 9 iOS and 12 Android captures")
