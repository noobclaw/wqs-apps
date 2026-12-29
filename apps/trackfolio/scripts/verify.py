#!/usr/bin/env python3
"""Offline source and resource gates, runnable before either SDK is installed."""
import json
import math
import plistlib
import re
import struct
import sys
import zlib
from pathlib import Path
from xml.etree import ElementTree as ET

root = Path(__file__).resolve().parents[1]
ios = root/'ios/TrackFolio'
main = root/'android/app/src/main'
res = main/'res'
workflows = root.parents[1]/'.github/workflows'
app = 'com.qunsheng.trackfolio'
sku = 'com.qunsheng.trackfolio.pro_yearly'
eula = 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/'
policy = 'https://bigpump.cc/privacy/'
langs = 'en zh-Hant zh-Hans ja ko de fr es pt-BR it'.split()
android = '{http://schemas.android.com/apk/res/android}'
if not __debug__:
    sys.exit("Run without -O")

def apple_table(path):
    table = {}
    for line in path.read_text().splitlines():
        match = re.fullmatch(r'"(\w+)" = (".*");',line)
        assert match, (path,line)
        key,quoted = match.groups()
        assert key not in table, (path,key)
        table[key] = json.loads(quoted)
    return table

keys = set()
tables = []
for locale in langs:
    folder = ios/(locale+'.lproj')
    values = apple_table(folder/'Localizable.strings')
    info = apple_table(folder/'InfoPlist.strings')
    assert info == dict(CFBundleDisplayName='TrackFolio', NSPhotoLibraryAddUsageDescription=values['photo_usage'])
    suffix = {'en':'','zh-Hant':'-b+zh+Hant','zh-Hans':'-b+zh+Hans','pt-BR':'-pt-rBR'}.get(locale,'-'+locale)
    strings = ET.parse(res/('values'+suffix)/'strings.xml').getroot()
    d = {item.attrib['name']:item.text for item in strings}
    assert len(d)==len(strings) and d.pop('app_name')=='TrackFolio'
    assert d==values, (locale,d.keys() ^ values.keys())
    if not keys:
        keys=set(values)
    assert len(keys)>=60 and keys==values.keys(), (locale, keys ^ values.keys())
    assert all(v.strip() and not re.search(r'TODO|FIXME|PLACEHOLDER',v,re.I) for v in values.values())
    assert values['annual_title'].startswith('TrackFolio Pro ') and values['per_year'].startswith('/ ')
    assert '24' in values['renewal'] and '2' in values['offer']
    assert all(values[k] for k in ('privacy','terms','manage_subscription','restore','retry'))
    assert not any(re.search(r'12[.,]99',v) for v in values.values()), locale
    assert values not in tables
    tables.append(values)
    print(locale, len(values), 'matching values + InfoPlist')
for key in ('photo_usage','renewal','manage_subscription','terms'):
    assert len({t[key] for t in tables})==len(langs),key

def read_files(paths):
    return '\n'.join(p.read_text() for p in paths)

swift = read_files(ios.rglob('*.swift'))
kotlin = read_files(main.rglob('*.kt'))
assert not set(re.findall(r'R\.string\.(\w+)',kotlin))-keys
assert not set(re.findall(r'\bs\.l\("(\w+)"\)',swift))-keys
for text in (swift,kotlin):
    for item in [sku,policy,eula,'lineascription@gmail.com']:
        assert item in text,item
    assert not re.search(r'\b12[.,]99\b|[$€£]\s*\d{2,}',text)
    assert not re.search(r'URL(?:Session|Connection)|Ok(?:Http)|Retro(?:fit)|Sock(?:et)|java\.net\.',text,re.I)
    for item in ['RouteReader','isSample','library.json.bak','atomicWrite','rpt','AltitudeMeters','coordinates']:
        assert item in text,item
# Keep historic design mockups out of the shipping copy and documentation checks.
obsolete = re.compile(
    r'pro[_]unlock|one[- ]time|no\s+subscription|one\s+purchase|(?<!\.)life[t]ime|yours\s+forever|non[- ]?consumable'
    r'|一次[买買购購]|无[需须]订阅|無[需須]訂閱|買い[切]|定期購入[な]し|평[생]|한\s+번\s+결제|구독\s+없음'
    r'|einmal(?:ig| kaufen)|kein\s+abo|achat\s+unique|sans\s+abonnement|(?:pago|compra)\s+únic[oa]'
    r'|sin\s+suscripción|sem\s+assinatura|acquisto\s+unico|senza\s+abbonamento',re.I)
sources = [p for folder in ('ios','android','scripts') for p in (root/folder).rglob('*')]
for path in [*sources,*root.glob('*.md'),*workflows.glob('trackfolio-*.yml')]:
    if not path.is_file() or any(part in ('build','DerivedData','.gradle','ci-out') for part in path.parts): continue
    if path.suffix not in {'.kt','.kts','.swift','.xml','.plist','.storekit','.strings','.yml','.toml','.py','.sh','.md'}: continue
    text=path.read_text()
    assert not obsolete.search(text),path
    if path.suffix=='.md' or root/'scripts' in path.parents: continue
    assert not re.search(r'com\.(?:laura|noobclaw)|256btc\.com|github\.com|com\.qunsheng\.(?!trackfolio\b)',text,re.I),path
    if path.suffix=='.xml': ET.parse(path)

project = (root/'ios/project.yml').read_text()
assert 'TARGETED_DEVICE_FAMILY: "1"' in project and '32LC7XDUPD' in project and '6853163537' in project
assert 'PRODUCT_BUNDLE_IDENTIFIER: '+app+'\n' in project
p=plistlib.loads((ios/'Info.plist').read_bytes())
assert p['CFBundleDisplayName']=='TrackFolio' and p['CFBundleLocalizations']==langs
assert p['UISupportedInterfaceOrientations']==['UIInterfaceOrientationPortrait'] and p['ITSAppUsesNonExemptEncryption'] is False
assert p['NSPhotoLibraryAddUsageDescription'] and not any(k.startswith('NS'+'Location') or k=='NSPhotoLibrary'+'UsageDescription' for k in p)
privacy=plistlib.loads((ios/'PrivacyInfo.xcprivacy').read_bytes())
assert privacy['NSPrivacyTracking'] is False and not privacy['NSPrivacyCollectedDataTypes']
for doc in ('PLAN.md','TEST-CASES.md','ACCEPTANCE.md'):
    body = (root/doc).read_text()
    assert all(item in body for item in (sku,'2026-12-29','$12.99/year',policy,eula)),doc

config=json.loads((root/'ios/TrackFolioTests/TrackFolio.storekit').read_text())
assert not config['products'] and not config['nonRenewingSubscriptions']
group, = config['subscriptionGroups']
assert group['name']=='TrackFolio Pro' and group['id']
product, = group['subscriptions']
assert product['subscriptionGroupID']==group['id'] and product['productID']==sku
assert product['type']=='RecurringSubscription' and product['recurringSubscriptionPeriod']=='P1Y'
assert product['displayPrice']=='12.99'
assert len({loc['locale'] for loc in product['localizations']})==len(langs)
assert {loc['displayName'] for loc in product['localizations']}=={t['annual_title'] for t in tables}
for item in ['Transaction.updates','Transaction.currentEntitlements','await tx.finish()','product.displayPrice',
             'tx.revocationDate','tx.expirationDate','AppStore.sync()','AppStore.showManageSubscriptions(in: scene)',
             'https://apps.apple.com/account/subscriptions','startAccessingSecurityScopedResource',
             'isExcludedFromBackup = true','itms-apps://itunes.apple.com/app/id6853163537?action=write-review']:
    assert item in swift,item
for src,settings,paywall,fmt in (
    (swift,'private var settings: some View','struct Paywall: View','s.l("{}")'),
    (kotlin,'private fun Settings(','private fun Paywall(','R.string.{}'),
):
    before,after = src.split(paywall,1)
    settings_body = before.split(settings,1)[1]
    assert fmt.format('manage_subscription') in settings_body
    for key in ('annual_title','per_year','renewal','privacy','terms'):
        assert fmt.format(key) in settings_body and fmt.format(key) in after, key
    assert 'displayPrice' in after and fmt.format('restore') in after and fmt.format('retry') in after

manifest=ET.parse(main/'AndroidManifest.xml').getroot()
assert [tag.get(android+'name') for tag in manifest if tag.tag.startswith('uses-permission')]==['com.android.vending.BILLING']
application=manifest.find('application')
assert all(application.get(android+k)=='false' for k in ('usesCleartextTraffic','allowBackup'))
assert application.find('activity').get(android+'screenOrientation')=='portrait'
merge=ET.parse(main.parent/'offline/merge.xml').getroot()
removed={tag.get(android+'name') for tag in merge if tag.get('{http://schemas.android.com/tools}node')=='remove'}
assert {'android.permission.INTERNET','android.permission.ACCESS_NETWORK_STATE'}<=removed
gradle=(root/'android/app/build.gradle.kts').read_text()
for item in [f'applicationId = "{app}"','src/offline/merge.xml','prepareRobolectricSdks','targetSdk = 35','minSdk = 26']:
    assert item in gradle,item
for item in ['Handler(Looper.getMainLooper())','acknowledgePurchase','purchase.isAcknowledged','applyProEntitlement','Lifecycle.Event.ON_RESUME','ReviewManagerFactory','market://details?id='+app,'openInputStream']:
    assert item in kotlin,item
billing = next(main.rglob('BillingManager.kt')).read_text()
assert billing.count('.setProductType(BillingClient.ProductType.SUBS)')==2
assert not re.search(r'ProductType[.]INAPP|oneTimePurchaseOfferDetails',kotlin)
assert re.search(r'^billing = "7[.]', (root/'android/gradle/libs.versions.toml').read_text(), re.M)
for item in ['.setProductId(PRODUCT_ID)','subscriptionOfferDetails?.firstOrNull()',
             'pricingPhaseList?.lastOrNull()?.formattedPrice','.setProductDetails(item).setOfferToken(offer.offerToken)',
             'Purchase.PurchaseState.PURCHASED','https://play.google.com/store/account/subscriptions',
             'LaunchedEffect(store) { store.refresh() }']:
    assert item in kotlin,item
assert 'fun setPro(' not in kotlin
assert '@RequiresApi' not in read_files((main.parent/'androidTest').rglob('*.kt'))
print('Identity, permissions, purchase configuration and source isolation passed')

def png(path,n):
    raw=path.read_bytes()
    assert raw[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack('>II',raw[16:24])==(n,n),path
    off=8
    while off<len(raw):
        length=int.from_bytes(raw[off:off+4],'big')
        payload=raw[off+4:off+8+length]
        assert zlib.crc32(payload)==int.from_bytes(raw[off+8+length:off+12+length],'big'),path
        off+=length+12
    assert off==len(raw) and payload==b'IEND'
    return raw
assert png(root/'design/icon-option-a.png',1024)==png(ios/'Assets.xcassets/AppIcon.appiconset/AppIcon.png',1024)
for bucket,factor in zip(['mdpi','hdpi','xhdpi','xxhdpi','xxxhdpi'],[1,1.5,2,3,4]):
    for suffix in ('','_round','_foreground','_background','_monochrome'):
        png(res/('mipmap-'+bucket)/('ic_launcher'+suffix+'.png'),int((48 if suffix in ('','_round') else 108)*factor))
for version in (26,33):
    for suffix in ('','_round'):
        layers=ET.parse(res/f'mipmap-anydpi-v{version}'/f'ic_launcher{suffix}.xml').getroot()
        assert [x.tag for x in layers]==['background','foreground']+(['monochrome'] if version==33 else [])
for name in ['summit','paper','night','printmap']:
    assert (ios/(name+'.jpg')).read_bytes()==(res/'drawable-nodpi'/(name+'.jpg')).read_bytes()
print('Approved icon, 25 launchers, four adaptive icons and relief assets passed')

def distance(a,b):
    y,x=map(math.radians,a)
    v,u=map(math.radians,b)
    h=math.sin((y-v)/2)**2+math.cos(y)*math.cos(v)*math.sin((x-u)/2)**2
    return 12742000*math.asin(math.sqrt(h))
for name,target in [('Dolomites_Seceda_Loop.gpx',14600),('Kyoto_Fushimi_Ridge.kml',8400),('Alpine_Pass_Garmin_Route.gpx',22100)]:
    raw=(ios/name).read_bytes()
    assert raw==(main/'assets'/name).read_bytes()
    tree=ET.fromstring(raw)
    if name.endswith('.kml'):
        points=[tuple(map(float,row.split(',')[1::-1])) for row in tree.find('.//{*}LineString/{*}coordinates').text.split()]
        assert len(tree.findall('.//{*}Point'))==3
    else:
        nodes=[node for node in tree.iter() if node.tag.split('}')[-1] in ('trkpt','rtept','rpt')]
        points=[(float(p.get('lat')),float(p.get('lon'))) for p in nodes]
        if target==14600:
            assert len(tree.findall('.//{*}wpt'))==6
            h=[float(n.find('{*}ele').text) for n in nodes]
            assert abs(sum(max(0,y-x) for x,y in zip(h,h[1:]))-892)<0.01
        else:
            assert len(tree.findall('.//{*}RoutePointExtension/{*}rpt'))==445
    d=sum(distance(a,b) for a,b in zip(points,points[1:]))
    assert abs(d-target)<12
    print(name,len(points),round(d,1),'m')
for kind in ['ios-ci','android-ci','testflight']:
    body=(workflows/('trackfolio-'+kind+'.yml')).read_text()
    assert 'scripts/verify.py' in body and app in body
    if kind=='testflight':
        assert "grep -Fq 'UPLOAD SUCCEEDED' upload.log" in body and 'APP_STORE_ID=6853163537' in body
    if kind=='android-ci':
        assert 'api-level: 35' in body and 'de-2.0x-large' in body and '8.11.1' in body
print('PASS · TrackFolio offline verification')
