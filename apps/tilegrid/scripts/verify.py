"""Pure standard library. Check release inputs without requiring a mobile SDK."""
from pathlib import Path
import argparse
import json
import plistlib
import re
import struct
import xml.etree.ElementTree as ET

root=Path(__file__).resolve().parents[1]
ios=root/"ios/TileGrid"
android=root/"android/app/src/main"
res=android/"res"
app="com.qunsheng.tilegrid"
yearly="com.qunsheng.tilegrid.pro_yearly"
privacy_url="https://bigpump.cc/privacy/"
terms_url="https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
apple_manage="https://apps.apple.com/account/subscriptions"
play_manage="https://play.google.com/store/account/subscriptions"
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("--merged-manifests", type=Path, nargs="+", default=[])
args=parser.parse_args()
languages="en zh-Hant zh-Hans ja ko de fr es pt-BR it".split()
rows=[row.split("|") for row in (root/"scripts/strings.txt").read_text().splitlines()]
assert all(len(row)==11 and all(row) for row in rows)
assert len({row[0] for row in rows})==len(rows)>=65

def table(path):
    lines=path.read_text().splitlines()
    result={key:json.loads(value) for key,value in re.findall(r'^"(.+?)" = (".*");$',path.read_text(),re.M)}
    assert len(result)==len(lines),path
    return result

for i,lang in enumerate(languages,1):
    folder=ios/(lang+".lproj")
    expected={row[0]:row[i] for row in rows}
    for key in ("unlock","subscribe","per_year","renewal","terms","privacy","manage","restored","inactive","restore_error"):
        assert expected[key].strip() and expected[key]!=key,(lang,key)
    assert "TileGrid Pro" in expected["unlock"] and "24" in expected["renewal"],lang
    assert "12.99" not in str(expected) and "12,99" not in str(expected),lang
    assert table(folder/"Localizable.strings")==expected,lang
    assert table(folder/"InfoPlist.strings")==dict(CFBundleDisplayName="TileGrid",NSPhotoLibraryAddUsageDescription=expected["permission"]),lang
    suffix={"en":"","zh-Hans":"-b+zh+Hans","zh-Hant":"-b+zh+Hant","pt-BR":"-pt-rBR"}.get(lang,"-"+lang)
    strings=ET.parse(res/("values"+suffix)/"strings.xml").getroot()
    assert {el.get("name")[3:]:el.text.strip('"') for el in strings}==expected,lang
    assert len(strings)==len(rows)
print(f"PASS  {len(rows)} keys × 10 languages × 2 platforms, localized add-only purpose strings")

ns="{http://schemas.android.com/apk/res/android}"
tools="{http://schemas.android.com/tools}"
billing="com.android.vending.BILLING"
allowed={billing, app+".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"}

def check_manifest(path, *, overlay=False, merged=False):
    manifest=ET.parse(path).getroot()
    permissions=[e for e in manifest if e.tag.startswith("uses-permission")]
    if overlay:
        marker=manifest.find(f"uses-permission[@{tools}node='removeAll']")
        assert marker is not None and ns+"name" not in marker.attrib, path
        permissions.remove(marker)
    actual={e.get(ns+"name") for e in permissions}
    assert actual <= allowed, (path, actual-allowed)
    assert manifest.find(f"uses-permission[@{ns}name='{billing}']") is not None, path
    if overlay:
        return
    application=manifest.find("application")
    assert all(application.get(ns+k)=="false" for k in ("allowBackup","usesCleartextTraffic")), path
    if merged:
        assert manifest.get("package")==app, path
    else:
        assert application.find("activity").get(ns+"screenOrientation")=="portrait", path

check_manifest(android/"AndroidManifest.xml")
check_manifest(android.parent/"offline.xml", overlay=True)
for path in args.merged_manifests:
    check_manifest(path, merged=True)
    print(f"PASS  merged application ID, permissions and privacy settings in {path}")
project=(root/"ios/project.yml").read_text()
for item in [app,"6853163887","32LC7XDUPD",'TARGETED_DEVICE_FAMILY: "1"',"ITSAppUsesNonExemptEncryption: false","[UIInterfaceOrientationPortrait]"]:
    assert item in project,item
assert "NSPhotoLibrary"+"UsageDescription" not in project
privacy=plistlib.loads((ios/"PrivacyInfo.xcprivacy").read_bytes())
assert not privacy["NSPrivacyTracking"] and not privacy["NSPrivacyCollectedDataTypes"]
config=json.loads((root/"ios/TileGridTests/TileGrid.storekit").read_text())
assert not config["products"] and not config["nonRenewingSubscriptions"]
group,=config["subscriptionGroups"]
product,=group["subscriptions"]
assert group["name"]=="TileGrid Pro" and group["id"]==product["subscriptionGroupID"]
assert product["type"]=="RecurringSubscription" and product["productID"]==yearly
assert product["recurringSubscriptionPeriod"]=="P1Y" and product["displayPrice"]=="12.99"
titles=next(row[1:] for row in rows if row[0]=="unlock")
assert titles[0]=="TileGrid Pro Annual"
assert sorted(loc["displayName"] for loc in product["localizations"])==sorted(titles)
assert len({loc["locale"] for loc in product["localizations"]})==len(languages)
gradle=(root/"android/app/build.gradle.kts").read_text()
assert 'listOf("debug", "release")' in gradle and 'sourceSets[variant].manifest.srcFile("src/offline.xml")' in gradle
for item in [app,"prepareRobolectricSdks","billing-ktx:7.1.1","review:2.0.2","4.14.1","8.7.3","2.0.21","2024.12.01"]:
    assert item in gradle,item
for folder,ext,manage,checks in [
    (ios,"*.swift",apple_manage,["Transaction.updates","Transaction.currentEntitlements","await tx.finish()",
        "tx.revocationDate","tx.expirationDate","AppStore.sync()","AppStore.showManageSubscriptions(in:",
        "product.displayPrice","isExcludedFromBackup = true","6853163887"]),
    (android,"*.kt",play_manage,["Handler(Looper.getMainLooper())","acknowledgePurchase","market://details?id="+app,
        "BillingClient.ProductType.SUBS","subscriptionOfferDetails","pricingPhaseList","formattedPrice",
        ".setOfferToken(offer.offerToken)","Purchase.PurchaseState.PURCHASED"])]:
    source="\n".join(p.read_text() for p in folder.rglob(ext))
    for check in checks+[yearly,privacy_url,terms_url,manage,"lineascription@gmail.com",'"per_year"','"manage"']:
        assert check in source,check
    for bad in ["URL"+"Session","NS"+"URLConnection","Http"+"URLConnection","Ok"+"Http","Retro"+"fit","Sock"+"et","java."+"net.","12.99","12,99","fun set"+"Pro(","NSPhotoLibrary"+"UsageDescription","ProductType."+"INAPP","oneTime"+"PurchaseOfferDetails"]:
        assert bad not in source,bad
    assert not re.search(r'com\.(?!qunsheng\.|android\.|google\.)\w+',source)
    urls=set(re.findall(r'https?://[^"\s]+',source))
    assert urls=={privacy_url,terms_url,manage},urls

# Exclude the XCTest attachment property from the sales-copy check.
legacy=re.compile(
    r"pro_" r"unlock|one\s+purchase|no\s+subscription|one[- ]time|non[- ]?consumable|zero\s+subscriptions|"
    r"(?<!\.)\blife" r"time\b|[買买](?:斷|断|い切り)|[無无][訂订][閱阅]|定期購入\s*なし|평\s*생|일회성\s*구매|구독\s*없음|"
    r"einmal(?:ig|kauf)|kein\s+abo|achat\s+unique|sans\s+abonnement|pago\s+único|sin\s+suscripción|"
    r"compra\s+única|sem\s+assinatura|acquisto\s+unico|nessun\s+abbonamento",re.I)
inputs=list(root.glob("*.md"))
for folder in (root/"ios",root/"android/app/src",root/"scripts"):
    inputs.extend(p for p in folder.rglob("*") if p.suffix in {".swift",".kt",".strings",".xml",".storekit",".txt",".py",".sh",".yml"}
                  and not {"DerivedData","ci-out","build"}.intersection(p.parts))
for path in inputs:
    match=legacy.search(path.read_text())
    assert not match,(path,match.group())
for path in (root/"ios/TileGridUITests/TileGridUITests.swift",root/"scripts/ci_results.py"):
    assert "layout-de-large-text" in path.read_text(),path
print("PASS  annual subscription, store URLs, localized disclosures, source isolation and manifest inputs")

icon=(root/"design/icon-option-a.png").read_bytes()
assert icon==(ios/"Assets.xcassets/AppIcon.appiconset/AppIcon.png").read_bytes()
for density,n in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"],[48,72,96,144,192]):
    for suffix in ["","_round","_foreground","_background","_monochrome"]:
        data=(res/("mipmap-"+density)/("ic_launcher"+suffix+".png")).read_bytes()
        size=n if suffix in ("","_round") else n*9//4
        assert data[:8]==b"\x89PNG\r\n\x1a\n" and struct.unpack(">II",data[16:24])==(size,size)
for version in [26,33]:
    for name in ["ic_launcher","ic_launcher_round"]:
        tree=ET.parse(res/f"mipmap-anydpi-v{version}"/(name+".xml"))
        assert [e.tag for e in tree.getroot()]==["background","foreground"]+(["monochrome"] if version==33 else [])
print("PASS  approved iOS master, 25 launcher PNGs, 4 adaptive icons")
ci=root.parents[1]/".github/workflows"
for kind in ("android-ci","ios-ci","testflight"):
    yml=(ci/f"tilegrid-{kind}.yml").read_text()
    assert "icon-option-a.png" in yml
    if kind=="android-ci":
        assert "verify.py --merged-manifests" in yml and "for variant in debug release" in yml
    else:
        assert app in yml
    if kind=="testflight":
        assert "grep -Fq 'UPLOAD SUCCEEDED' upload.log" in yml and "APP_STORE_ID=6853163887" in yml
print("PASS  workflow inputs")
