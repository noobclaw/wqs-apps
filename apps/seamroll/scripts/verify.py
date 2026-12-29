#!/usr/bin/env python3
"""Portable resource, identity, and offline release checks. No third-party dependencies."""
import json
import os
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
sku = "com.qunsheng.seamroll.pro_yearly"
terms = "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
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


obsolete = re.compile(
    r"pro[_]unlock|one\s+purchase|yours\s+forever|one[- ]time|no\s+subscription|(?<!\.)\blife(?:time)\b|non[- ]?consumable|"
    r"一次[买買购購]|永久使用|買い[切き]り|一度の購入|평[생]|einmal(ig| kaufen)|"
    r"achat\s+unique|un seul achat|pago\s+único|compra\s+única|compra para sempre|compra para siempre|"
    r"acquisto\s+unico|acquisto per sempre", re.I)
ignored = {".build", "build", ".gradle", "DerivedData", "design", "ci-out"}
text_types = {".swift", ".kt", ".strings", ".xml", ".storekit", ".md", ".py", ".sh", ".yml", ".kts"}
for folder, dirs, files in os.walk(root):
    dirs[:] = [name for name in dirs if name not in ignored]
    for name in files:
        path = Path(folder) / name
        if path.suffix in text_types and path != Path(__file__).resolve():
            match = obsolete.search(path.read_text())
            assert not match, (path, match.group())

base = strings(ios / "en.lproj/Localizable.strings")
assert len(base) >= 70
permissions = set()
for tag, suffix in zip(languages, variants):
    folder = ios / (tag + ".lproj")
    values = strings(folder / "Localizable.strings")
    assert values.keys() == base.keys(), (tag, values.keys() ^ base.keys())
    assert "SeamRoll Pro" in values["annual"] and values["annual"] != "SeamRoll Pro", tag
    assert values["yearPrice"].count("{price}") == 1 and "/" in values["yearPrice"], tag
    assert "24" in values["renewal"] and "once" not in values, tag
    assert not any(re.search(r"9[.,]99", value) for value in values.values()), tag
    if tag != "en":
        for key in ("annual", "yearPrice", "renewal", "subscribe", "manage", "terms", "privacy"):
            assert values[key] != base[key], (tag, key)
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
config = json.loads((root / "ios/SeamRollTests/SeamRoll.storekit").read_text())
assert not config["products"] and not config["nonRenewingSubscriptions"]
group, = config["subscriptionGroups"]
product, = group["subscriptions"]
assert group["name"] == "SeamRoll Pro" and group["id"] == product["subscriptionGroupID"]
assert product["type"] == "RecurringSubscription" and product["productID"] == sku
assert product["recurringSubscriptionPeriod"] == "P1Y" and product["displayPrice"] == "9.99"
assert len({entry["locale"] for entry in product["localizations"]}) == len(languages)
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
    for literal in [sku,terms,"https://bigpump.cc/privacy/","lineascription@gmail.com","displayPrice"]:
        assert literal in source, literal
    keys = set(re.findall(r'\bt\("([A-Za-z]+)"\)',source))
    assert keys <= base.keys(), keys-base.keys()
    assert not set(re.findall(r'com\.qunsheng\.([a-z]+)',source))-{"seamroll"}
store = (ios / "Store.swift").read_text()
for token in ["Transaction.currentEntitlements", "Transaction.updates", "expirationDate", "revocationDate",
              "await tx.finish()", "AppStore.sync()"]:
    assert token in store, token
panels = (ios / "Panels.swift").read_text()
assert "AppStore.showManageSubscriptions" in panels and "https://apps.apple.com/account/subscriptions" in panels
for view in (panels.split("var settings:")[1].split("var exports:")[0], panels.split("var checkout:")[1]):
    assert all(key in view for key in ("termsLink", "policyLink", 's.t("renewal")', "annualPrice("))
kotlin = android / "java/com/qunsheng/seamroll"
billing = (kotlin / "Store.kt").read_text()
for token in ["BillingClient.ProductType.SUBS", "subscriptionOfferDetails", "pricingPhaseList", "formattedPrice",
              ".setOfferToken(offer.offerToken)", "Handler(Looper.getMainLooper())", "acknowledgePurchase"]:
    assert token in billing, token
assert "ProductType."+"INAPP" not in billing
panels = (kotlin / "Panels.kt").read_text()
assert "https://play.google.com/store/account/subscriptions" in panels
for view in (panels.split("fun Settings(")[1].split("fun Bars(")[0], panels.split("fun ColumnScope.Paywall(")[1]):
    assert all(key in view for key in ("external(activity,s,termsUrl)", "external(activity,s,privacyUrl)",
                                       's.t("renewal")', "annualPrice("))
print("Annual StoreKit and Play subscriptions, offer token, management and legal links OK")
flight = (workflows / "seamroll-testflight.yml").read_text()
for token in ["grep -Fq 'UPLOAD SUCCEEDED' upload.log","APP_STORE_ID=6853164262",app,"icon-option-a.png"]:
    assert token in flight
for platform in ["android","ios"]:
    assert "scripts/verify.py" in (workflows / f"seamroll-{platform}-ci.yml").read_text()
print("Identity, product configuration, privacy and source isolation OK")
